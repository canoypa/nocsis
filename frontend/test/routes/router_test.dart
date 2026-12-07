import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nocsis/components/page_body.dart';
import 'package:nocsis/generated/api_client/api.enums.swagger.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/features/classroom/cron_provider.dart';
import 'package:nocsis/providers/firebase.dart';
import 'package:nocsis/providers/me.dart';
import 'package:nocsis/routes/router.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// ログインした直後のトークン。本人確認が要る画面にも、そのまま入れる
class _JustLoggedInToken extends Fake implements IdTokenResult {
  static final _loggedInAt = DateTime(2020);

  @override
  DateTime get authTime => _loggedInAt;

  @override
  DateTime get issuedAtTime => _loggedInAt;

  @override
  String get signInProvider => 'google.com';

  @override
  Map<String, dynamic>? get claims => null;
}

/// テストでは画像を取りに行けないので、アイコンの画像を持たない人にする
// ignore: must_be_immutable
class _UserWithoutPhoto extends MockUser {
  _UserWithoutPhoto()
    : super(
        uid: 'u1',
        email: 'taro@example.com',
        idTokenResult: _JustLoggedInToken(),
      );

  @override
  String? get photoURL => null;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('未ログインで保護ページを開くとログイン画面へ直接遷移する', (tester) async {
    tester.binding.platformDispatcher.defaultRouteNameTestValue =
        '/groups/test-group/console';

    final container = ProviderContainer(
      overrides: [
        firebaseAuthProvider.overrideWithValue(
          MockFirebaseAuth(signedIn: false),
        ),
      ],
    );

    addTearDown(container.dispose);
    addTearDown(
      tester.binding.platformDispatcher.clearDefaultRouteNameTestValue,
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: Consumer(
          builder: (context, ref, child) {
            final router = ref.watch(routerProvider);
            return MaterialApp.router(routerConfig: router);
          },
        ),
      ),
    );

    expect(find.text('管理コンソール'), findsNothing);

    await tester.pump();

    expect(
      container
          .read(routerProvider)
          .routeInformationProvider
          .value
          .uri
          .toString(),
      startsWith('/login?continue-uri='),
    );
    expect(find.text('ログイン'), findsWidgets);
    expect(find.text('Google で続行'), findsOneWidget);
    expect(find.text('管理コンソール'), findsNothing);

    await tester.pumpAndSettle();

    expect(find.text('ログイン'), findsWidgets);
    expect(find.text('Google で続行'), findsOneWidget);
    expect(find.text('管理コンソール'), findsNothing);
  });

  Future<ProviderContainer> pumpRouter(
    WidgetTester tester,
    String location,
    MockFirebaseAuth auth, {
    Me? me,
  }) async {
    tester.binding.platformDispatcher.defaultRouteNameTestValue = location;
    final container = ProviderContainer(
      overrides: [
        firebaseAuthProvider.overrideWithValue(auth),
        if (me != null)
          meProvider(auth.currentUser!.uid).overrideWith((ref) async => me),
        // 教室の画面の時計のタイマーは、テストが終わるときにまだ残っている
        for (final format in ['* * * * *', '*/15 * * * *', '0 0 * * *'])
          cronProvider(format).overrideWithValue(DateTime(2026)),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(
      tester.binding.platformDispatcher.clearDefaultRouteNameTestValue,
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: Consumer(
          builder: (context, ref, child) =>
              MaterialApp.router(routerConfig: ref.watch(routerProvider)),
        ),
      ),
    );
    await tester.pump();

    return container;
  }

  String currentLocation(ProviderContainer container) => container
      .read(routerProvider)
      .routeInformationProvider
      .value
      .uri
      .toString();

  testWidgets('端末の匿名アカウントのままでも、ログイン画面を開ける', (tester) async {
    final container = await pumpRouter(
      tester,
      '/login',
      MockFirebaseAuth(signedIn: true, mockUser: MockUser(isAnonymous: true)),
    );

    expect(currentLocation(container), '/login');
  });

  testWidgets('サインアウトされた端末は、登録を待つ画面に戻す', (tester) async {
    SharedPreferences.setMockInitialValues({'display_device': true});

    final container = await pumpRouter(
      tester,
      '/groups/g1/classroom',
      MockFirebaseAuth(signedIn: false),
    );

    expect(currentLocation(container), '/display');
  });

  testWidgets('QR コードから開いた登録画面に、そのまま留まる', (tester) async {
    SharedPreferences.setMockInitialValues({'latest_group_id': 'g1'});

    final container = await pumpRouter(
      tester,
      '/display/register?code=123456',
      MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: 'u1')),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(currentLocation(container), '/display/register?code=123456');
  });

  group('端末の匿名アカウント', () {
    final device = MockUser(uid: 'd1', isAnonymous: true);
    const registered = Me(
      memberships: [
        Membership(
          group: MembershipGroup(id: 'g1', name: 'グループ'),
          permissions: [Permission.groupRead, Permission.memberRead],
        ),
      ],
    );

    for (final location in ['/', '/groups/g1', '/groups/g1/settings']) {
      testWidgets('登録前に $location を開くと、登録を待つ画面に戻す', (tester) async {
        final container = await pumpRouter(
          tester,
          location,
          MockFirebaseAuth(signedIn: true, mockUser: device),
          me: const Me(memberships: []),
        );
        await tester.pump();

        expect(currentLocation(container), '/display');
      });

      testWidgets('登録後に $location を開くと、教室の画面に戻す', (tester) async {
        final container = await pumpRouter(
          tester,
          location,
          MockFirebaseAuth(signedIn: true, mockUser: device),
          me: registered,
        );
        await tester.pump();

        expect(currentLocation(container), '/groups/g1/classroom');
      });
    }

    testWidgets('QR コードから開いた登録画面は、ログインしてから開く', (tester) async {
      final container = await pumpRouter(
        tester,
        '/display/register?code=123456',
        MockFirebaseAuth(signedIn: true, mockUser: device),
      );
      await tester.pump();

      expect(
        Uri.parse(currentLocation(container)).queryParameters['continue-uri'],
        '/display/register?code=123456',
      );
    });
  });

  group('設定', () {
    /// 本文の題の上にある、一覧へ戻るボタン
    final pageBack = find.descendant(
      of: find.byType(PageBody),
      matching: find.byTooltip('戻る'),
    );

    const member = Me(
      memberships: [
        Membership(
          group: MembershipGroup(id: 'g1', name: 'グループ'),
          permissions: [Permission.groupRead],
        ),
      ],
    );

    Future<ProviderContainer> open(WidgetTester tester, String location) async {
      final container = await pumpRouter(
        tester,
        location,
        MockFirebaseAuth(signedIn: true, mockUser: _UserWithoutPhoto()),
        me: member,
      );
      await tester.pumpAndSettle();
      return container;
    }

    testWidgets('設定の本人確認の URL を開くと「本人確認」に留まる', (tester) async {
      final container = await open(
        tester,
        '/groups/g1/settings/reauthenticate',
      );

      expect(currentLocation(container), '/groups/g1/settings/reauthenticate');
      expect(find.text('本人確認'), findsOneWidget);
    });

    testWidgets('メールアドレスの「変更する」で、設定のアプリバーのまま変更の画面を開き、戻るで設定に戻る', (tester) async {
      await open(tester, '/groups/g1/settings');

      await tester.tap(find.text('変更する'));
      await tester.pumpAndSettle();

      expect(find.text('メールアドレスの変更'), findsOneWidget);
      expect(
        find.descendant(of: find.byType(AppBar), matching: find.text('設定')),
        findsOneWidget,
      );

      await tester.tap(pageBack);
      await tester.pumpAndSettle();

      expect(find.text('メールアドレスの変更'), findsNothing);
      expect(find.text('アカウント'), findsOneWidget);
    });

    testWidgets('変更の画面でアプリバーの戻るを押すと、設定の画面を飛ばして設定を出る', (tester) async {
      // 出た先のホームが日付を出す
      await initializeDateFormatting('ja_JP');
      final container = await open(tester, '/groups/g1/settings');
      await tester.tap(find.text('変更する'));
      await tester.pumpAndSettle();

      await tester.tap(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.byTooltip('戻る'),
        ),
      );
      await tester.pumpAndSettle();

      expect(currentLocation(container), '/groups/g1');
    });

    testWidgets('積んで開いた設定の変更の画面でアプリバーの戻るを押すと、設定を開いた元へ戻る', (tester) async {
      final container = await open(tester, '/licenses');
      unawaited(container.read(routerProvider).push('/groups/g1/settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('変更する'));
      await tester.pumpAndSettle();

      await tester.tap(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.byTooltip('戻る'),
        ),
      );
      await tester.pumpAndSettle();

      expect(currentLocation(container), '/licenses');
    });

    testWidgets('スマホの幅の変更の画面では、設定のアプリバーを出さず、戻るは本文の1つだけ', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await open(tester, '/groups/g1/settings/email');

      expect(find.byType(AppBar), findsNothing);
      expect(find.byTooltip('戻る'), findsOneWidget);
    });

    testWidgets('直接開いた変更の画面の戻るで、設定の画面へ移る', (tester) async {
      final container = await open(tester, '/groups/g1/settings/email');

      await tester.tap(pageBack);
      await tester.pumpAndSettle();

      expect(currentLocation(container), '/groups/g1/settings');
    });

    testWidgets('設定の画面の題は、アプリバーに出す', (tester) async {
      await open(tester, '/groups/g1/settings');

      expect(
        find.descendant(of: find.byType(AppBar), matching: find.text('設定')),
        findsOneWidget,
      );
    });
  });
}
