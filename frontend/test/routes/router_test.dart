import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nocsis/components/page_title.dart';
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
    Future<Me> Function()? loadMe,
  }) async {
    tester.binding.platformDispatcher.defaultRouteNameTestValue = location;
    final container = ProviderContainer(
      overrides: [
        firebaseAuthProvider.overrideWithValue(auth),
        if (me != null)
          meProvider(auth.currentUser!.uid).overrideWith((ref) async => me),
        if (loadMe != null)
          meProvider(auth.currentUser!.uid).overrideWith((ref) => loadMe()),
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

  group('教室ディスプレイの QR コードから開く', () {
    Membership membership(String id, List<Permission> permissions) =>
        Membership(
          group: MembershipGroup(id: id, name: id),
          permissions: permissions,
        );
    final canRegister = Permission.values.toList();
    const viewer = [Permission.groupRead];

    for (final (name, latest, memberships, expected) in [
      (
        '最後に開いたグループで登録できれば、そのグループ',
        'g2',
        [membership('g1', canRegister), membership('g2', canRegister)],
        '/groups/g2/console/displays/register?code=123456',
      ),
      (
        '最後に開いたグループで登録できなければ、登録できる最初のグループ',
        'g1',
        [membership('g1', viewer), membership('g2', canRegister)],
        '/groups/g2/console/displays/register?code=123456',
      ),
    ]) {
      testWidgets('$nameの登録の画面へ、コードを持って移る', (tester) async {
        SharedPreferences.setMockInitialValues({'latest_group_id': latest});

        final container = await pumpRouter(
          tester,
          '/display/register?code=123456',
          MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: 'u1')),
          me: Me(memberships: memberships),
        );
        await tester.pump(const Duration(milliseconds: 100));

        expect(currentLocation(container), expected);
      });
    }

    testWidgets('6桁でないコードは渡さず、コードを打つ登録の画面を開く', (tester) async {
      SharedPreferences.setMockInitialValues({});

      final container = await pumpRouter(
        tester,
        '/display/register?code=12345678',
        MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: 'u1')),
        me: Me(memberships: [membership('g1', canRegister)]),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(
        currentLocation(container),
        '/groups/g1/console/displays/register',
      );
    });

    testWidgets('登録できるグループが無ければ、一度だけ取り直す（後から管理者にされた直後のため）', (tester) async {
      SharedPreferences.setMockInitialValues({});
      var loads = 0;

      final container = await pumpRouter(
        tester,
        '/display/register?code=123456',
        MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: 'u1')),
        loadMe: () async => Me(
          memberships: [membership('g1', loads++ == 0 ? viewer : canRegister)],
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(
        currentLocation(container),
        '/groups/g1/console/displays/register?code=123456',
      );
    });

    testWidgets('権限が取れなければ、最後に開いたグループへコードを持って移る', (tester) async {
      SharedPreferences.setMockInitialValues({'latest_group_id': 'g1'});

      final container = await pumpRouter(
        tester,
        '/display/register?code=123456',
        MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: 'u1')),
        loadMe: () async => throw Exception('offline'),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(
        currentLocation(container),
        '/groups/g1/console/displays/register?code=123456',
      );
    });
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
    final appBarBack = find.descendant(
      of: find.byType(AppBar),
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

    testWidgets('メールアドレスの「変更する」で変更の画面を開き、アプリバーの戻るで設定に戻る', (tester) async {
      final container = await open(tester, '/groups/g1/settings');

      await tester.tap(find.text('変更する'));
      await tester.pumpAndSettle();

      expect(find.text('メールアドレスの変更'), findsOneWidget);

      await tester.tap(appBarBack);
      await tester.pumpAndSettle();

      expect(currentLocation(container), '/groups/g1/settings');
      expect(find.text('メールアドレスの変更'), findsNothing);
      expect(find.text('アカウント'), findsOneWidget);
    });

    testWidgets('変更の画面では、戻るはアプリバーの1つだけ', (tester) async {
      await open(tester, '/groups/g1/settings/email');

      expect(find.byTooltip('戻る'), findsOneWidget);
    });

    testWidgets('変更の画面の題は、アプリバーでなく本文の見出しに出す', (tester) async {
      await open(tester, '/groups/g1/settings/email');

      expect(
        find.descendant(
          of: find.byType(PageTitle),
          matching: find.text('メールアドレスの変更'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('メールアドレスの変更'),
        ),
        findsNothing,
      );
    });

    testWidgets('直接開いた変更の画面の戻るで、設定の画面へ移る', (tester) async {
      final container = await open(tester, '/groups/g1/settings/email');

      await tester.tap(appBarBack);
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
