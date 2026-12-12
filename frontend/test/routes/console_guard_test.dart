import 'dart:async';

import 'package:chopper/chopper.dart' as chopper;
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocsis/core/history_traversals.dart';
import 'package:nocsis/generated/api_client/api.enums.swagger.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/auth.dart';
import 'package:nocsis/providers/firebase.dart';
import 'package:nocsis/core/in_app_navigation.dart';
import 'package:nocsis/routes/router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/mock_api_client.dart';

void main() {
  late MockApi mockApi;
  late ProviderContainer container;

  late Me me;

  void givenPermissions(List<Permission> permissions) {
    me = Me(
      memberships: [
        Membership(
          group: const MembershipGroup(id: 'g1', name: 'グループ'),
          permissions: permissions,
        ),
      ],
    );
    when(() => mockApi.apiV1MeGet())
        .thenAnswer((_) async => chopper.Response(http.Response('', 200), me));
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    mockApi = MockApi();
    container = ProviderContainer(
      overrides: [
        firebaseAuthProvider.overrideWithValue(
          MockFirebaseAuth(signedIn: true),
        ),
        // モックユーザーのアバターは外部の画像で、テストでは読み込めずに失敗する。
        // アバターを読み込み中のままにして画像を取りに行かせない
        authProvider.overrideWith((ref) => const Stream.empty()),
        apiClientProvider.overrideWith((ref) async => mockApi),
      ],
      // 失敗時のリトライのタイマーがテストの後に残らないようにする
      retry: (_, _) => null,
    );
  });

  tearDown(() => container.dispose());

  Future<void> pumpApp(WidgetTester tester, String initialLocation) async {
    tester.binding.platformDispatcher.defaultRouteNameTestValue =
        initialLocation;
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
    await tester.pumpAndSettle();
  }

  testWidgets('group.update を持たない相手がコンソールの URL を開くと 404 を出す', (tester) async {
    givenPermissions([Permission.groupRead, Permission.memberRead]);

    await pumpApp(tester, '/groups/g1/console');

    expect(find.text('404: Page not found'), findsOneWidget);
    expect(find.text('管理コンソール'), findsNothing);
  });

  testWidgets('別のグループの権限ではコンソールを開けない', (tester) async {
    givenPermissions(Permission.values.toList());

    await pumpApp(tester, '/groups/g2/console');

    expect(find.text('404: Page not found'), findsOneWidget);
  });

  testWidgets('group.update を持つ相手はコンソールを開ける', (tester) async {
    givenPermissions([Permission.groupRead, Permission.groupUpdate]);

    await pumpApp(tester, '/groups/g1/console');

    expect(find.text('404: Page not found'), findsNothing);
    expect(find.text('管理コンソール'), findsWidgets);
  });

  testWidgets('メンバーを管理できない相手はメンバー画面を開けない', (tester) async {
    givenPermissions([Permission.groupRead, Permission.groupUpdate]);

    await pumpApp(tester, '/groups/g1/console/member');

    expect(find.text('404: Page not found'), findsOneWidget);
  });

  testWidgets('member.read を持たない相手が Classroom の URL を開くと 404 を出す', (
    tester,
  ) async {
    givenPermissions([Permission.groupRead]);

    await pumpApp(tester, '/groups/g1/classroom');

    expect(find.text('404: Page not found'), findsOneWidget);
  });

  String currentLocation() => container
      .read(routerProvider)
      .routeInformationProvider
      .value
      .uri
      .toString();

  testWidgets('開けない画面は URL を変えずにその場で 404 を出す', (tester) async {
    givenPermissions([Permission.groupRead]);

    await pumpApp(tester, '/groups/g1/console');

    expect(find.text('404: Page not found'), findsOneWidget);
    expect(currentLocation(), '/groups/g1/console');
  });

  testWidgets('どのルートにも当たらない URL も、その場で 404 を出す', (tester) async {
    givenPermissions([Permission.groupRead]);

    await pumpApp(tester, '/no-such-page');

    expect(find.text('404: Page not found'), findsOneWidget);
    expect(currentLocation(), '/no-such-page');
  });

  testWidgets('開けないグループを覚えていたら忘れる（トップからまた飛ばされないように）', (tester) async {
    SharedPreferences.setMockInitialValues({'latest_group_id': 'g2'});
    givenPermissions(Permission.values.toList());

    await pumpApp(tester, '/groups/g2/console');

    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getString('latest_group_id'), isNull);
  });

  testWidgets('開けないときは一度だけ取り直す（後から追加された直後のため）', (tester) async {
    givenPermissions([Permission.groupRead]);
    var calls = 0;
    when(() => mockApi.apiV1MeGet()).thenAnswer((_) async {
      calls++;
      return chopper.Response(
        http.Response('', 200),
        Me(
          memberships: [
            Membership(
              group: const MembershipGroup(id: 'g1', name: 'グループ'),
              permissions: calls == 1
                  ? [Permission.groupRead]
                  : Permission.values.toList(),
            ),
          ],
        ),
      );
    });

    await pumpApp(tester, '/groups/g1/console');

    expect(calls, 2);
    expect(currentLocation(), '/groups/g1/console');
  });

  testWidgets('権限が取れないときは通す（判定はサーバがする）', (tester) async {
    when(() => mockApi.apiV1MeGet()).thenAnswer(
      (_) async => chopper.Response<Me>(http.Response('', 500), null),
    );

    await pumpApp(tester, '/groups/g1/console');

    expect(currentLocation(), '/groups/g1/console');
  });

  group('教室ディスプレイのダイアログ', () {
    setUp(() {
      when(() => mockApi.apiV1GroupsGroupIdDisplaysGet(groupId: 'g1'))
          .thenAnswer(
            (_) async => chopper.Response(
              http.Response('', 200),
              Displays(
                items: [
                  Display(
                    id: 'd1',
                    name: '黒板横',
                    createdAt: DateTime(2026, 11, 1),
                    removedAt: null,
                  ),
                ],
              ),
            ),
          );
    });

    for (final (button, finder, text) in [
      ('登録を解除', find.byTooltip('登録を解除'), '「黒板横」の登録を解除しますか？'),
    ]) {
      testWidgets('「$button」で開いたダイアログは、ブラウザの戻るで閉じる', (tester) async {
        givenPermissions(Permission.values.toList());
        await pumpApp(tester, '/groups/g1/console/displays');
        final provider = container
            .read(routerProvider)
            .routeInformationProvider;
        final beforeOpening = provider.value;

        await tester.tap(finder);
        await tester.pumpAndSettle();
        expect(find.text(text), findsOneWidget);

        // ブラウザの戻るは、popstate と、開く前の履歴の URL と state を新しく作ったものの両方で届く
        historyTraversals.traversed();
        provider.didPushRouteInformation(
          RouteInformation(uri: beforeOpening.uri, state: beforeOpening.state),
        );
        await tester.pumpAndSettle();

        expect(find.text(text), findsNothing);
        expect(currentLocation(), '/groups/g1/console/displays');
      });
    }

    testWidgets('ダイアログは URL を持たないので、URL で開こうとしても開かない', (tester) async {
      givenPermissions(Permission.values.toList());

      await pumpApp(tester, '/groups/g1/console/displays/d1/remove');

      expect(find.text('404: Page not found'), findsOneWidget);
      expect(find.text('「黒板横」の登録を解除しますか？'), findsNothing);
    });
  });

  group('教室ディスプレイの登録の画面', () {
    const location = '/groups/g1/console/displays/register';

    setUp(() {
      when(() => mockApi.apiV1GroupsGroupIdDisplaysGet(groupId: 'g1'))
          .thenAnswer(
            (_) async =>
                chopper.Response(http.Response('', 200), Displays(items: [])),
          );
    });

    testWidgets('URL で開くとその画面に留まり、← で一覧へ戻る', (tester) async {
      givenPermissions(Permission.values.toList());

      await pumpApp(tester, location);
      expect(currentLocation(), location);
      expect(find.text('教室ディスプレイを登録'), findsOneWidget);

      await tester.tap(find.byTooltip('戻る'));
      await tester.pumpAndSettle();

      expect(currentLocation(), '/groups/g1/console/displays');
    });

    testWidgets('一覧から開き、ブラウザの戻るで一覧へ戻る', (tester) async {
      givenPermissions(Permission.values.toList());
      await pumpApp(tester, '/groups/g1/console/displays');
      final provider = container.read(routerProvider).routeInformationProvider;
      final beforeOpening = provider.value;

      // 「ディスプレイを登録」と同じく go で開く。このテストでは権限を読む uid が無く、ボタンは出ない
      container.read(routerProvider).go(location);
      await tester.pumpAndSettle();
      expect(currentLocation(), location);

      provider.didPushRouteInformation(beforeOpening);
      await tester.pumpAndSettle();

      expect(currentLocation(), '/groups/g1/console/displays');
      expect(find.text('教室ディスプレイを登録'), findsNothing);
    });

    for (final size in [const Size(400, 800), const Size(1280, 800)]) {
      testWidgets('幅 ${size.width} でも、コンソールのアプリバーやナビを出さずに ← を出す', (
        tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        givenPermissions(Permission.values.toList());

        await pumpApp(tester, location);

        expect(find.text('管理コンソール'), findsNothing);
        expect(find.byTooltip('メニュー'), findsNothing);
        expect(find.text('教室ディスプレイ'), findsNothing);
        expect(find.byTooltip('戻る'), findsOneWidget);
      });
    }

    testWidgets('登録の画面が滑って入る間も、下のナビは教室ディスプレイを選んだままにする', (tester) async {
      tester.view.physicalSize = const Size(700, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      givenPermissions(Permission.values.toList());
      await pumpApp(tester, '/groups/g1/console/displays');

      container.read(routerProvider).go(location);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
      expect(
        (rail.destinations[rail.selectedIndex!].label as Text).data,
        '教室ディスプレイ',
      );
    });

    testWidgets('教室ディスプレイを登録できない相手には 404 を出す', (tester) async {
      givenPermissions(
        Permission.values
            .where((p) => p != Permission.roleBindingCreate)
            .toList(),
      );

      await pumpApp(tester, location);

      expect(find.text('404: Page not found'), findsOneWidget);
    });
  });

  group('教室ディスプレイの名前の変更のダイアログ', () {
    const location = '/groups/g1/console/displays/d1/rename';

    setUp(() {
      when(() => mockApi.apiV1GroupsGroupIdDisplaysGet(groupId: 'g1'))
          .thenAnswer(
            (_) async => chopper.Response(
              http.Response('', 200),
              Displays(
                items: [
                  Display(
                    id: 'd1',
                    name: '黒板横',
                    createdAt: DateTime(2026, 11, 1),
                    removedAt: null,
                  ),
                ],
              ),
            ),
          );
    });

    testWidgets('URL で開くと一覧の上にダイアログを出し、キャンセルで一覧へ戻る', (tester) async {
      givenPermissions(Permission.values.toList());

      await pumpApp(tester, location);
      expect(currentLocation(), location);
      expect(find.widgetWithText(TextField, '名前'), findsOneWidget);
      expect(find.text('登録済みの端末'), findsOneWidget);

      await tester.tap(find.widgetWithText(TextButton, 'キャンセル'));
      await tester.pumpAndSettle();

      expect(currentLocation(), '/groups/g1/console/displays');
      expect(find.widgetWithText(TextField, '名前'), findsNothing);
    });

    testWidgets('一覧から開き、ブラウザの戻るで一覧へ戻る', (tester) async {
      givenPermissions(Permission.values.toList());
      await pumpApp(tester, '/groups/g1/console/displays');
      final provider = container.read(routerProvider).routeInformationProvider;
      final beforeOpening = provider.value;

      container.read(routerProvider).go(location, extra: openedInApp);
      await tester.pumpAndSettle();
      expect(currentLocation(), location);

      provider.didPushRouteInformation(beforeOpening);
      await tester.pumpAndSettle();

      expect(currentLocation(), '/groups/g1/console/displays');
      expect(find.widgetWithText(TextField, '名前'), findsNothing);
    });

    testWidgets('送っている間にブラウザで戻っても、変えられなかったらダイアログに留まって知らせる', (tester) async {
      givenPermissions(Permission.values.toList());
      final response = Completer<chopper.Response<Display>>();
      when(
        () => mockApi.apiV1GroupsGroupIdDisplaysDisplayIdPatch(
          groupId: 'g1',
          displayId: 'd1',
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) => response.future);
      await pumpApp(tester, '/groups/g1/console/displays');
      final provider = container.read(routerProvider).routeInformationProvider;
      final beforeOpening = provider.value;
      container.read(routerProvider).go(location, extra: openedInApp);
      await tester.pumpAndSettle();

      await tester.enterText(find.widgetWithText(TextField, '名前'), '前方');
      await tester.pump();
      await tester.tap(find.widgetWithText(TextButton, '保存'));
      await tester.pump();
      provider.didPushRouteInformation(beforeOpening);
      await tester.pump();
      response.completeError(Exception('network'));
      await tester.pumpAndSettle();

      expect(currentLocation(), location);
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('問題が発生しました。'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('送っている間にブラウザで戻り、変えられたら、一覧に戻ってそこに留まる', (tester) async {
      givenPermissions(Permission.values.toList());
      final response = Completer<chopper.Response<Display>>();
      when(
        () => mockApi.apiV1GroupsGroupIdDisplaysDisplayIdPatch(
          groupId: 'g1',
          displayId: 'd1',
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) => response.future);
      await pumpApp(tester, '/groups/g1/console/displays');
      final provider = container.read(routerProvider).routeInformationProvider;
      final beforeOpening = provider.value;
      container.read(routerProvider).go(location, extra: openedInApp);
      await tester.pumpAndSettle();

      await tester.enterText(find.widgetWithText(TextField, '名前'), '前方');
      await tester.pump();
      await tester.tap(find.widgetWithText(TextButton, '保存'));
      await tester.pump();
      provider.didPushRouteInformation(beforeOpening);
      await tester.pump();
      response.complete(
        chopper.Response(
          http.Response('', 200),
          Display(
            id: 'd1',
            name: '前方',
            createdAt: DateTime(2026, 11, 1),
            removedAt: null,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(currentLocation(), '/groups/g1/console/displays');
      expect(find.text('登録済みの端末'), findsOneWidget);
    });

    testWidgets('教室ディスプレイの名前を変えられない相手には 404 を出す', (tester) async {
      givenPermissions(
        Permission.values.where((p) => p != Permission.displayUpdate).toList(),
      );

      await pumpApp(tester, location);

      expect(find.text('404: Page not found'), findsOneWidget);
    });
  });
  group('先生の追加のダイアログ', () {
    const location = '/groups/g1/console/member/teachers/new';

    setUp(() {
      when(
        () => mockApi.apiV1GroupsGroupIdTeachersGet(groupId: 'g1'),
      ).thenAnswer(
        (_) async =>
            chopper.Response(http.Response('', 200), const Teachers(items: [])),
      );
    });

    // 下の画面も同じ最初のフレームで作られ、その中の Navigator がフォーカスを取りに来る
    testWidgets('URL で開くと名前の欄にフォーカスがあり、Esc で一覧へ戻る', (tester) async {
      givenPermissions(Permission.values.toList());

      await pumpApp(tester, location);
      final name = find.descendant(
        of: find.widgetWithText(TextField, '名前'),
        matching: find.byType(EditableText),
      );
      expect(tester.widget<EditableText>(name).focusNode.hasFocus, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(currentLocation(), '/groups/g1/console/member');
      expect(find.byType(AlertDialog), findsNothing);
    });
  });
}
