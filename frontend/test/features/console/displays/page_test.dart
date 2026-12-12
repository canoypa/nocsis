import 'dart:async';

import 'package:chopper/chopper.dart' as chopper;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocsis/components/notice_text.dart';
import 'package:nocsis/core/pending_operations_exit.dart';
import 'package:nocsis/components/problem_notice.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/features/console/displays/page.dart';
import 'package:nocsis/features/console/displays/register/page.dart';
import 'package:nocsis/features/console/displays/rename_dialog.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/current_group_id.dart';
import 'package:nocsis/providers/me.dart';
import 'package:nocsis/generated/api_client/api.enums.swagger.dart';
import 'package:nocsis/routes/dialog_page.dart';
import 'package:nocsis/routes/router.dart';

import '../../../helpers/mock_api_client.dart';

chopper.Response<T> _response<T>(int status, [T? body]) =>
    chopper.Response(http.Response('', status), body);

/// 教室ディスプレイの画面と、その下の登録の画面と名前の変更のダイアログだけを持つルーター
GoRouter displaysRouter(String initialLocation) {
  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: initialLocation,
    routes: [
      GoRoute(
        path: '/groups/:groupId/console/displays',
        builder: (context, state) => ProviderScope(
          overrides: [currentGroupIdProvider.overrideWithValue('g1')],
          child: const Scaffold(
            body: SingleChildScrollView(child: ConsoleDisplaysPage()),
          ),
        ),
        routes: [
          GoRoute(
            path: RegisterDisplayPageRoute.path,
            onExit: (context, state) => settleBeforeExit(context),
            builder: (context, state) => ProviderScope(
              overrides: [currentGroupIdProvider.overrideWithValue('g1')],
              child: const RegisterDisplayPage(),
            ),
          ),
          GoRoute(
            path: RenameDisplayDialogRoute.path,
            pageBuilder: (context, state) => DialogPage(
              key: state.pageKey,
              goParent: (context) => context.go('/groups/g1/console/displays'),
              child: ProviderScope(
                overrides: [currentGroupIdProvider.overrideWithValue('g1')],
                child: RenameDisplayDialog(
                  displayId: state.pathParameters['displayId']!,
                ),
              ),
            ),
          ),
        ],
      ),
    ],
  );
}

void main() {
  late MockApi mockApi;

  final active = Display(
    id: 'd1',
    name: '1年1組 黒板横',
    createdAt: DateTime(2026, 11, 1),
    removedAt: null,
  );
  final removed = Display(
    id: 'd2',
    name: '3年2組 後方',
    createdAt: DateTime(2026, 10, 1),
    removedAt: DateTime(2026, 11, 20),
  );

  setUpAll(() {
    registerFallbackValue(const DisplayCreateJson(code: '', name: ''));
    registerFallbackValue(const DisplayPatchJson(name: ''));
  });

  setUp(() {
    mockApi = MockApi();
    when(() => mockApi.apiV1GroupsGroupIdDisplaysGet(groupId: 'g1')).thenAnswer(
      (_) async => _response(200, Displays(items: [active, removed])),
    );
  });

  Future<GoRouter> pumpPage(
    WidgetTester tester, {
    String location = '/groups/g1/console/displays',
    List<Permission>? permissions,
    bool settle = true,
  }) async {
    final router = displaysRouter(location);
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWith((ref) async => mockApi),
          currentUidProvider.overrideWithValue('u1'),
          meProvider('u1').overrideWith(
            (ref) async => Me(
              memberships: [
                Membership(
                  group: const MembershipGroup(id: 'g1', name: '3年1組'),
                  permissions: permissions ?? Permission.values.toList(),
                ),
              ],
            ),
          ),
        ],
        retry: (_, _) => null,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    // 読み込み中は下の一覧のスケルトンが動き続けるので、待たずに返す
    await (settle ? tester.pumpAndSettle() : tester.pump());
    return router;
  }

  String currentLocation(GoRouter router) =>
      router.routeInformationProvider.value.uri.toString();

  testWidgets('登録が解除された端末は、そうと分かるように出す', (tester) async {
    await pumpPage(tester);

    expect(find.text('1年1組 黒板横'), findsOneWidget);
    expect(find.text('3年2組 後方'), findsOneWidget);
    expect(find.text('登録が解除されています。使うときは端末で登録し直してください。'), findsOneWidget);
    expect(find.byTooltip('登録を解除'), findsOneWidget);
    expect(find.byTooltip('閉じる'), findsOneWidget);
  });

  testWidgets('登録が解除された端末を一覧から除けなかったら、見出しの直下に知らせ、一覧を読み直す', (tester) async {
    when(
      () => mockApi.apiV1GroupsGroupIdDisplaysDisplayIdDelete(
        groupId: 'g1',
        displayId: 'd2',
      ),
    ).thenAnswer((_) async => _response(500));
    await pumpPage(tester);

    await tester.tap(find.byTooltip('閉じる'));
    await tester.pumpAndSettle();

    expect(find.text(unexpectedProblemMessage), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    verify(() => mockApi.apiV1GroupsGroupIdDisplaysGet(groupId: 'g1'))
        .called(2);
  });

  testWidgets('読み込み中は一覧の形のスケルトンを出し、読み込んだら端末に替える', (tester) async {
    final response = Completer<chopper.Response<Displays>>();
    when(() => mockApi.apiV1GroupsGroupIdDisplaysGet(groupId: 'g1'))
        .thenAnswer((_) => response.future);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentGroupIdProvider.overrideWithValue('g1'),
          apiClientProvider.overrideWith((ref) async => mockApi),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: ConsoleDisplaysPage()),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.bySemanticsLabel('読み込み中'), findsOneWidget);
    expect(find.text('1年1組 黒板横'), findsNothing);

    response.complete(_response(200, Displays(items: [active])));
    await tester.pumpAndSettle();

    expect(find.bySemanticsLabel('読み込み中'), findsNothing);
    expect(find.text('1年1組 黒板横'), findsOneWidget);
  });

  testWidgets('1台も無いときも、一覧の場所を出す', (tester) async {
    when(() => mockApi.apiV1GroupsGroupIdDisplaysGet(groupId: 'g1'))
        .thenAnswer((_) async => _response(200, const Displays(items: [])));
    await pumpPage(tester);

    expect(find.text('登録済みの端末'), findsOneWidget);
    expect(find.text('まだありません。'), findsOneWidget);
  });

  testWidgets('読み込めなければ、一覧の場所に問題が発生したと出す', (tester) async {
    when(() => mockApi.apiV1GroupsGroupIdDisplaysGet(groupId: 'g1'))
        .thenAnswer((_) async => _response(500));

    await pumpPage(tester);

    expect(
      find.widgetWithText(NoticeText, unexpectedProblemMessage),
      findsOneWidget,
    );
  });

  testWidgets('端末で開く URL をコピーすると、SnackBar とボタンの両方で知らせる', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    await pumpPage(tester);

    await tester.tap(find.byTooltip('URL をコピー'));
    await tester.pump();

    expect(copied, endsWith('/display'));
    expect(find.text('URL をコピーしました'), findsOneWidget);
    expect(find.byTooltip('コピーしました'), findsOneWidget);

    // SnackBar は出きってから数え始め、4 秒で消える
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('URL をコピーしました'), findsNothing);
    expect(find.byTooltip('URL をコピー'), findsOneWidget);
  });

  testWidgets('知らせが出ている間にもう一度コピーしても、知らせを出し直さず、ボタンの知らせも残す', (tester) async {
    var copies = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') copies++;
        return null;
      },
    );
    await pumpPage(tester);

    await tester.tap(find.byTooltip('URL をコピー'));
    await tester.pumpAndSettle();
    final shown = tester.widget<SnackBar>(find.byType(SnackBar));

    await tester.tap(find.byTooltip('コピーしました'));
    await tester.pumpAndSettle();

    expect(copies, 2);
    expect(tester.widget<SnackBar>(find.byType(SnackBar)), same(shown));
    expect(find.byTooltip('コピーしました'), findsOneWidget);
  });

  testWidgets('確かめてから登録を解除する', (tester) async {
    when(
      () => mockApi.apiV1GroupsGroupIdDisplaysDisplayIdDelete(
        groupId: 'g1',
        displayId: 'd1',
      ),
    ).thenAnswer((_) async => _response(204));
    await pumpPage(tester);

    await tester.tap(find.byTooltip('登録を解除'));
    await tester.pumpAndSettle();
    expect(find.text('「1年1組 黒板横」の登録を解除しますか？'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, '登録を解除'));
    await tester.pumpAndSettle();

    expect(find.text('「1年1組 黒板横」の登録を解除しますか？'), findsNothing);
    verify(
      () => mockApi.apiV1GroupsGroupIdDisplaysDisplayIdDelete(
        groupId: 'g1',
        displayId: 'd1',
      ),
    ).called(1);
  });

  testWidgets('登録を解除できなければ、ダイアログを閉じずに見出しの直下に知らせる', (tester) async {
    when(
      () => mockApi.apiV1GroupsGroupIdDisplaysDisplayIdDelete(
        groupId: 'g1',
        displayId: 'd1',
      ),
    ).thenAnswer((_) async => _response(500));
    await pumpPage(tester);

    await tester.tap(find.byTooltip('登録を解除'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, '登録を解除'));
    await tester.pumpAndSettle();

    expect(find.text('「1年1組 黒板横」の登録を解除しますか？'), findsOneWidget);
    expect(find.text(unexpectedProblemMessage), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('解除の返事を待つ間にキャンセルを押したら、解除できてから閉じる', (tester) async {
    final response = Completer<chopper.Response<dynamic>>();
    when(
      () => mockApi.apiV1GroupsGroupIdDisplaysDisplayIdDelete(
        groupId: 'g1',
        displayId: 'd1',
      ),
    ).thenAnswer((_) => response.future);
    await pumpPage(tester);

    await tester.tap(find.byTooltip('登録を解除'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, '登録を解除'));
    await tester.pump();
    await tester.tap(find.text('キャンセル'));
    await tester.pumpAndSettle();
    expect(find.text('「1年1組 黒板横」の登録を解除しますか？'), findsOneWidget);

    response.complete(_response(204));
    await tester.pumpAndSettle();

    expect(find.text('「1年1組 黒板横」の登録を解除しますか？'), findsNothing);
  });

  testWidgets('解除の返事を待つ間にキャンセルを押しても、解除できなければ閉じずに知らせる', (tester) async {
    final response = Completer<chopper.Response<dynamic>>();
    when(
      () => mockApi.apiV1GroupsGroupIdDisplaysDisplayIdDelete(
        groupId: 'g1',
        displayId: 'd1',
      ),
    ).thenAnswer((_) => response.future);
    await pumpPage(tester);

    await tester.tap(find.byTooltip('登録を解除'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, '登録を解除'));
    await tester.pump();
    await tester.tap(find.text('キャンセル'));
    await tester.pumpAndSettle();
    expect(find.text('「1年1組 黒板横」の登録を解除しますか？'), findsOneWidget);

    response.complete(_response(500));
    await tester.pumpAndSettle();

    expect(find.text('「1年1組 黒板横」の登録を解除しますか？'), findsOneWidget);
    expect(find.text(unexpectedProblemMessage), findsOneWidget);
  });

  testWidgets('教室ディスプレイを登録できない相手には「ディスプレイを登録」を出さない', (tester) async {
    await pumpPage(
      tester,
      permissions: [Permission.roleBindingRead, Permission.displayUpdate],
    );

    expect(find.text('ディスプレイを登録'), findsNothing);
    expect(find.text('1年1組 黒板横'), findsOneWidget);
  });

  testWidgets('教室ディスプレイの名前を変えられない相手には「名前を変更」を出さない', (tester) async {
    await pumpPage(
      tester,
      permissions: Permission.values
          .where((p) => p != Permission.displayUpdate)
          .toList(),
    );

    expect(find.text('1年1組 黒板横'), findsOneWidget);
    expect(find.byTooltip('名前を変更'), findsNothing);
  });

  testWidgets('コードが見つからなければ、登録の画面にそう出す', (tester) async {
    when(
      () => mockApi.apiV1GroupsGroupIdDisplaysPost(
        groupId: 'g1',
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async => _response(404));
    await pumpPage(tester);

    await tester.tap(find.text('ディスプレイを登録'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'コード'), '123456');
    await tester.enterText(find.widgetWithText(TextField, '名前（任意）'), ' 前方 ');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '登録'));
    await tester.pumpAndSettle();

    verify(
      () => mockApi.apiV1GroupsGroupIdDisplaysPost(
        groupId: 'g1',
        body: const DisplayCreateJson(code: '123456', name: '前方'),
      ),
    ).called(1);
    expect(find.text('コードが違うか、期限が切れています。ディスプレイのコードを確かめてください。'), findsOneWidget);
  });

  testWidgets('名前は空のままでも登録でき、登録したら一覧に戻って読み直す', (tester) async {
    when(
      () => mockApi.apiV1GroupsGroupIdDisplaysPost(
        groupId: 'g1',
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async => _response(201));
    final router = await pumpPage(tester);

    await tester.tap(find.text('ディスプレイを登録'));
    await tester.pumpAndSettle();
    expect(currentLocation(router), '/groups/g1/console/displays/register');
    await tester.enterText(find.widgetWithText(TextField, 'コード'), '123456');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '登録'));
    await tester.pumpAndSettle();

    verify(
      () => mockApi.apiV1GroupsGroupIdDisplaysPost(
        groupId: 'g1',
        body: const DisplayCreateJson(code: '123456', name: ''),
      ),
    ).called(1);
    expect(currentLocation(router), '/groups/g1/console/displays');
    verify(() => mockApi.apiV1GroupsGroupIdDisplaysGet(groupId: 'g1'))
        .called(2);
  });

  testWidgets('登録の画面を URL で開いて登録したら、一覧へ移る', (tester) async {
    when(
      () => mockApi.apiV1GroupsGroupIdDisplaysPost(
        groupId: 'g1',
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async => _response(201));
    final router = await pumpPage(
      tester,
      location: '/groups/g1/console/displays/register',
    );

    await tester.enterText(find.widgetWithText(TextField, 'コード'), '123456');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '登録'));
    await tester.pumpAndSettle();

    expect(currentLocation(router), '/groups/g1/console/displays');
    expect(find.text('1年1組 黒板横'), findsOneWidget);
  });

  testWidgets('/displays/register を開くと、登録の画面に留まる', (tester) async {
    final router = await pumpPage(
      tester,
      location: '/groups/g1/console/displays/register',
    );

    expect(currentLocation(router), '/groups/g1/console/displays/register');
    expect(find.text('ディスプレイに表示されているコードを入力してください。'), findsOneWidget);
  });

  testWidgets('名前を変えると、ダイアログを閉じて一覧に新しい名前を出す', (tester) async {
    when(
      () => mockApi.apiV1GroupsGroupIdDisplaysDisplayIdPatch(
        groupId: 'g1',
        displayId: 'd1',
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async {
      when(() => mockApi.apiV1GroupsGroupIdDisplaysGet(groupId: 'g1'))
          .thenAnswer(
            (_) async => _response(
              200,
              Displays(
                items: [
                  active.copyWith(name: '前方'),
                  removed,
                ],
              ),
            ),
          );
      return _response(204);
    });
    await pumpPage(tester);

    await tester.tap(find.byTooltip('名前を変更'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '名前'), '前方');
    await tester.pump();
    await tester.tap(find.widgetWithText(TextButton, '保存'));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(TextButton, '保存'), findsNothing);
    expect(find.text('前方'), findsOneWidget);
    expect(find.text('1年1組 黒板横'), findsNothing);
  });

  testWidgets('登録の返事を待つ間に戻ろうとしたら、登録できてから一覧へ戻って読み直す', (tester) async {
    final response = Completer<chopper.Response<Display>>();
    when(
      () => mockApi.apiV1GroupsGroupIdDisplaysPost(
        groupId: 'g1',
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) => response.future);
    final router = await pumpPage(tester);

    await tester.tap(find.text('ディスプレイを登録'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'コード'), '123456');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '登録'));
    await tester.pump();
    router.pop();
    await tester.pumpAndSettle();
    expect(find.widgetWithText(FilledButton, '登録'), findsOneWidget);

    response.complete(_response(201));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(FilledButton, '登録'), findsNothing);
    verify(() => mockApi.apiV1GroupsGroupIdDisplaysGet(groupId: 'g1'))
        .called(2);
  });

  for (final (way, close) in [
    (
      'Esc',
      (WidgetTester tester) => tester.sendKeyEvent(LogicalKeyboardKey.escape),
    ),
    (
      'キャンセル',
      (WidgetTester tester) =>
          tester.tap(find.widgetWithText(TextButton, 'キャンセル')),
    ),
  ]) {
    testWidgets('名前の変更を送っている間に$wayで閉じようとしても、結果が出るまで閉じず、変えられたら閉じて一覧を読み直す', (
      tester,
    ) async {
      final response = Completer<chopper.Response<Display>>();
      when(
        () => mockApi.apiV1GroupsGroupIdDisplaysDisplayIdPatch(
          groupId: 'g1',
          displayId: 'd1',
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) => response.future);
      await pumpPage(tester);

      await tester.tap(find.byTooltip('名前を変更'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, '名前'), '前方');
      await tester.pump();
      await tester.tap(find.widgetWithText(TextButton, '保存'));
      await tester.pump();
      await close(tester);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);

      response.complete(_response(204));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      verify(() => mockApi.apiV1GroupsGroupIdDisplaysGet(groupId: 'g1'))
          .called(2);
    });

    testWidgets('名前の変更を送っている間に$wayで閉じようとして、変えられなかったら、ダイアログに留まって知らせる', (
      tester,
    ) async {
      final response = Completer<chopper.Response<Display>>();
      when(
        () => mockApi.apiV1GroupsGroupIdDisplaysDisplayIdPatch(
          groupId: 'g1',
          displayId: 'd1',
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) => response.future);
      await pumpPage(tester);

      await tester.tap(find.byTooltip('名前を変更'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, '名前'), '前方');
      await tester.pump();
      await tester.tap(find.widgetWithText(TextButton, '保存'));
      await tester.pump();
      await close(tester);
      await tester.pump();

      response.completeError(Exception('network'));
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('問題が発生しました。'),
        ),
        findsOneWidget,
      );
      expect(find.byType(SnackBar), findsNothing);
      // 留まったあとも、もう一度閉じられる
      await tester.tap(find.widgetWithText(TextButton, 'キャンセル'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
    });
  }

  for (final (status, message) in [
    (404, 'コードが違うか、期限が切れています。ディスプレイのコードを確かめてください。'),
    (500, unexpectedProblemMessage),
  ]) {
    testWidgets('登録の返事を待つ間に戻ろうとしても、登録できなかったら ($status) 画面に留まって知らせ、もう一度戻れる', (
      tester,
    ) async {
      final response = Completer<chopper.Response<Display>>();
      when(
        () => mockApi.apiV1GroupsGroupIdDisplaysPost(
          groupId: 'g1',
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) => response.future);
      await pumpPage(tester);

      await tester.tap(find.text('ディスプレイを登録'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'コード'), '123456');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, '登録'));
      await tester.pump();
      await tester.tap(find.byTooltip('戻る'));
      await tester.pump();

      response.complete(_response(status));
      await tester.pumpAndSettle();

      expect(find.text(message), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);

      await tester.tap(find.byTooltip('戻る'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(FilledButton, '登録'), findsNothing);
    });
  }

  group('名前の変更のダイアログを URL で開く', () {
    testWidgets('名前を変えるまでは保存できない', (tester) async {
      await pumpPage(tester, location: '/groups/g1/console/displays/d1/rename');

      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '1年1組 黒板横',
      );
      final save = find.widgetWithText(TextButton, '保存');
      expect(tester.widget<TextButton>(save).onPressed, isNull);

      await tester.enterText(find.widgetWithText(TextField, '名前'), '前方');
      await tester.pump();
      expect(tester.widget<TextButton>(save).onPressed, isNotNull);
    });

    testWidgets('URL で開いても、読み込めたら欄にフォーカスを入れる', (tester) async {
      final loaded = Completer<chopper.Response<Displays>>();
      when(() => mockApi.apiV1GroupsGroupIdDisplaysGet(groupId: 'g1'))
          .thenAnswer((_) => loaded.future);
      await pumpPage(
        tester,
        location: '/groups/g1/console/displays/d1/rename',
        settle: false,
      );

      loaded.complete(_response(200, Displays(items: [active])));
      await tester.pumpAndSettle();

      final field = tester.widget<EditableText>(
        find.descendant(
          of: find.byType(TextField),
          matching: find.byType(EditableText),
        ),
      );
      expect(field.focusNode.hasFocus, isTrue);
    });

    testWidgets('変えられなかったら、見出しの直下に出してそこへフォーカスを移し、ダイアログに留まる', (tester) async {
      when(
        () => mockApi.apiV1GroupsGroupIdDisplaysDisplayIdPatch(
          groupId: 'g1',
          displayId: 'd1',
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => _response(500));
      await pumpPage(tester, location: '/groups/g1/console/displays/d1/rename');

      await tester.enterText(find.widgetWithText(TextField, '名前'), '前方');
      await tester.pump();
      await tester.tap(find.widgetWithText(TextButton, '保存'));
      await tester.pumpAndSettle();

      final problem = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('問題が発生しました。'),
      );
      expect(problem, findsOneWidget);
      // どの欄のエラーにも読めないよう、欄より上に出す
      expect(
        tester.getBottomLeft(problem).dy,
        lessThan(tester.getTopLeft(find.byType(TextField)).dy),
      );
      final focused = tester.binding.focusManager.primaryFocus!.context!;
      expect(
        find.descendant(
          of: find.byWidget(focused.widget),
          matching: find.text('問題が発生しました。'),
        ),
        findsOneWidget,
      );
      // 入力は残る
      expect(find.widgetWithText(TextField, '前方'), findsOneWidget);
    });

    for (final (name, id) in [('登録を解除した', 'd2'), ('一覧にない', 'd9')]) {
      testWidgets('$name端末は、見つからないと出す', (tester) async {
        await pumpPage(
          tester,
          location: '/groups/g1/console/displays/$id/rename',
        );

        expect(find.text('教室ディスプレイが見つかりませんでした。'), findsOneWidget);
        expect(find.byType(TextField), findsNothing);

        // 欄が無くても Esc で閉じて、一覧へ戻る
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('教室ディスプレイが見つかりませんでした。'), findsNothing);
        expect(find.text('1年1組 黒板横'), findsOneWidget);
      });
    }

    testWidgets('一覧を読み込めなかったら、そう出す', (tester) async {
      when(() => mockApi.apiV1GroupsGroupIdDisplaysGet(groupId: 'g1'))
          .thenAnswer((_) async => _response(500));
      await pumpPage(tester, location: '/groups/g1/console/displays/d1/rename');

      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text(unexpectedProblemMessage),
        ),
        findsOneWidget,
      );
      expect(find.byType(TextField), findsNothing);
    });
  });
}
