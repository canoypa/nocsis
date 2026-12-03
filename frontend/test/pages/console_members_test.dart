import 'dart:async';

import 'package:chopper/chopper.dart' as chopper;
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocsis/generated/api_client/api.enums.swagger.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/auth.dart';
import 'package:nocsis/providers/firebase.dart';
import 'package:nocsis/providers/members.dart';
import 'package:nocsis/routes/router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/mock_api_client.dart';

chopper.Response<T> _response<T>(int status, [T? body]) =>
    chopper.Response(http.Response('', status), body);

const _path = '/groups/g1/console/member';

void main() {
  late MockApi mockApi;
  late ProviderContainer container;
  late List<Member> members;

  void givenMembers(List<String> names) {
    members = [
      for (final (index, name) in names.indexed)
        Member(id: 'm${index + 1}', number: index + 1, name: name),
    ];
  }

  setUpAll(() {
    registerFallbackValue(const MembersCreateJson(names: []));
    registerFallbackValue(const MembersDeleteJson(ids: []));
    registerFallbackValue(const MembersOrderJson(moves: []));
    registerFallbackValue(const MemberPatchJson(name: ''));
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    mockApi = MockApi();
    givenMembers(['生徒 一郎', '生徒 二郎', '生徒 三郎']);
    when(() => mockApi.apiV1MeGet()).thenAnswer(
      (_) async => _response(
        200,
        Me(
          memberships: [
            Membership(
              group: const MembershipGroup(id: 'g1', name: '3年1組'),
              permissions: Permission.values.toList(),
            ),
          ],
        ),
      ),
    );
    when(() => mockApi.apiV1GroupsGroupIdMembersGet(groupId: 'g1'))
        .thenAnswer((_) async => _response(200, Members(items: members)));
    container = ProviderContainer(
      overrides: [
        firebaseAuthProvider.overrideWithValue(
          MockFirebaseAuth(signedIn: true),
        ),
        // モックユーザーのアバターは外部の画像で、テストでは読み込めずに失敗する
        authProvider.overrideWith((ref) => const Stream.empty()),
        apiClientProvider.overrideWith((ref) async => mockApi),
      ],
      retry: (_, _) => null,
    );
  });

  tearDown(() => container.dispose());

  Future<void> pumpApp(WidgetTester tester, String location) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.binding.platformDispatcher.defaultRouteNameTestValue = location;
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
    await tester.pumpAndSettle();
  }

  String currentLocation() => container
      .read(routerProvider)
      .routeInformationProvider
      .value
      .uri
      .toString();

  testWidgets('メンバーの画面の URL に留まり、出席番号の順に並べる', (tester) async {
    await pumpApp(tester, _path);

    expect(currentLocation(), _path);
    // 上から順に、同じ高さに番号と名前が並ぶ
    double top(String text) => tester.getCenter(find.text(text)).dy;
    final rows = [
      (top('1'), top('生徒 一郎')),
      (top('2'), top('生徒 二郎')),
      (top('3'), top('生徒 三郎')),
    ];
    expect(rows.map((r) => r.$1), rows.map((r) => r.$2));
    expect(rows.map((r) => r.$1).toList(), [...rows.map((r) => r.$1)]..sort());
  });

  testWidgets('いなければ、まだいないと出す', (tester) async {
    givenMembers([]);

    await pumpApp(tester, _path);

    expect(find.text('まだいません。'), findsOneWidget);
  });

  testWidgets('追加のダイアログの URL に留まり、名前を送って閉じる', (tester) async {
    when(
      () => mockApi.apiV1GroupsGroupIdMembersPost(
        groupId: 'g1',
        body: any(named: 'body'),
      ),
    ).thenAnswer(
      (_) async => _response(
        201,
        const Members(
          items: [Member(id: 'm4', number: 4, name: '生徒 四郎')],
        ),
      ),
    );
    await pumpApp(tester, '$_path/add');
    expect(currentLocation(), '$_path/add');

    await tester.enterText(find.byType(TextField), ' 生徒 四郎 ');
    await tester.pump();
    await tester.tap(find.widgetWithText(TextButton, '追加'));
    await tester.pumpAndSettle();

    final body =
        verify(
              () => mockApi.apiV1GroupsGroupIdMembersPost(
                groupId: 'g1',
                body: captureAny(named: 'body'),
              ),
            ).captured.single
            as MembersCreateJson;
    expect(body.names, ['生徒 四郎']);
    expect(find.text('メンバーを追加'), findsNothing);
  });

  /// クリップボードにこの文字を入れておく

  testWidgets('削除のモードで選んだ人を、確かめてから削除する', (tester) async {
    when(
      () => mockApi.apiV1GroupsGroupIdMembersDeletePost(
        groupId: 'g1',
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async => _response(200, const Members(items: [])));
    await pumpApp(tester, _path);

    await tester.tap(find.widgetWithText(OutlinedButton, '削除'));
    await tester.pump();
    await tester.tap(find.text('生徒 一郎'));
    await tester.tap(find.text('生徒 三郎'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '削除'));
    await tester.pumpAndSettle();

    expect(find.text('2人を削除しますか？'), findsOneWidget);
    expect(find.text('生徒 一郎、生徒 三郎'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, '削除'));
    await tester.pumpAndSettle();

    final body =
        verify(
              () => mockApi.apiV1GroupsGroupIdMembersDeletePost(
                groupId: 'g1',
                body: captureAny(named: 'body'),
              ),
            ).captured.single
            as MembersDeleteJson;
    expect(body.ids, unorderedEquals(['m1', 'm3']));
    // 削除のモードを抜ける
    expect(find.widgetWithText(FilledButton, '追加'), findsOneWidget);
  });

  testWidgets('選んだ後にいなくなった人は、数えず送らない', (tester) async {
    when(
      () => mockApi.apiV1GroupsGroupIdMembersDeletePost(
        groupId: 'g1',
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async => _response(200, const Members(items: [])));
    await pumpApp(tester, _path);

    await tester.tap(find.widgetWithText(OutlinedButton, '削除'));
    await tester.pump();
    await tester.tap(find.text('生徒 一郎'));
    await tester.tap(find.text('生徒 三郎'));
    await tester.pump();
    // 別の人が生徒 三郎を消し、一覧を読み直した
    givenMembers(['生徒 一郎', '生徒 二郎']);
    container.invalidate(membersProvider('g1'));
    await tester.pumpAndSettle();

    expect(find.text('1人を選択中'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '削除'));
    await tester.pumpAndSettle();
    expect(find.text('1人を削除しますか？'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, '削除'));
    await tester.pumpAndSettle();

    final body =
        verify(
              () => mockApi.apiV1GroupsGroupIdMembersDeletePost(
                groupId: 'g1',
                body: captureAny(named: 'body'),
              ),
            ).captured.single
            as MembersDeleteJson;
    expect(body.ids, ['m1']);
  });

  testWidgets('見出しのチェックボックスで、全員を選んで外す', (tester) async {
    await pumpApp(tester, _path);

    await tester.tap(find.widgetWithText(OutlinedButton, '削除'));
    await tester.pump();
    await tester.tap(find.byType(Checkbox).first);
    await tester.pump();
    expect(find.text('3人を選択中'), findsOneWidget);

    await tester.tap(find.byType(Checkbox).first);
    await tester.pump();
    expect(find.text('0人を選択中'), findsOneWidget);
  });

  testWidgets('生徒がいなければ、削除のモードに入れない', (tester) async {
    givenMembers([]);
    await pumpApp(tester, _path);

    expect(
      tester
          .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, '削除'))
          .onPressed,
      isNull,
    );
  });

  testWidgets('削除のモードはキャンセルで抜け、何も消さない', (tester) async {
    await pumpApp(tester, _path);

    await tester.tap(find.widgetWithText(OutlinedButton, '削除'));
    await tester.pump();
    await tester.tap(find.byTooltip('キャンセル'));
    await tester.pump();

    expect(find.widgetWithText(FilledButton, '追加'), findsOneWidget);
    verifyNever(
      () => mockApi.apiV1GroupsGroupIdMembersDeletePost(
        groupId: any(named: 'groupId'),
        body: any(named: 'body'),
      ),
    );
  });

  testWidgets('つまみをドラッグして並べ替えると、動かした人と前に来る人を送る', (tester) async {
    when(
      () => mockApi.apiV1GroupsGroupIdMembersOrderPatch(
        groupId: 'g1',
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async => _response(200, const Members(items: [])));
    await pumpApp(tester, _path);

    final handle = find.byIcon(Symbols.drag_indicator).first;
    final gesture = await tester.startGesture(tester.getCenter(handle));
    await gesture.moveBy(const Offset(0, 20));
    await tester.pump();
    await gesture.moveBy(const Offset(0, 200));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    final body =
        verify(
              () => mockApi.apiV1GroupsGroupIdMembersOrderPatch(
                groupId: 'g1',
                body: captureAny(named: 'body'),
              ),
            ).captured.single
            as MembersOrderJson;
    expect(body.moves.map((m) => (m.id, m.after)), [('m1', 'm3')]);
  });

  testWidgets('続けて並べ替えると、前の保存を待ってから次の動きを送る', (tester) async {
    final first = Completer<chopper.Response<Members>>();
    final sent = <List<(String, String?)>>[];
    when(
      () => mockApi.apiV1GroupsGroupIdMembersOrderPatch(
        groupId: 'g1',
        body: any(named: 'body'),
      ),
    ).thenAnswer((invocation) {
      final body = invocation.namedArguments[#body] as MembersOrderJson;
      sent.add([for (final m in body.moves) (m.id, m.after)]);
      return sent.length == 1
          ? first.future
          : Future.value(_response(200, const Members(items: [])));
    });
    await pumpApp(tester, _path);

    Future<void> dragFirstDown() async {
      final handle = find.byIcon(Symbols.drag_indicator).first;
      final gesture = await tester.startGesture(tester.getCenter(handle));
      await gesture.moveBy(const Offset(0, 20));
      await tester.pump();
      await gesture.moveBy(const Offset(0, 200));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
    }

    await dragFirstDown();
    await dragFirstDown();
    expect(sent, [
      [('m1', 'm3')],
    ]);

    first.complete(_response(200, const Members(items: [])));
    await tester.pumpAndSettle();
    // 一郎を末尾へ動かした後の 二郎・三郎・一郎 から、二郎を末尾へ
    expect(sent, [
      [('m1', 'm3')],
      [('m2', 'm1')],
    ]);
  });

  testWidgets('並べ替えを保存できなければ、待っている並べ替えは送らずに読み直す', (tester) async {
    final first = Completer<chopper.Response<Members>>();
    final sent = <MembersOrderJson>[];
    when(
      () => mockApi.apiV1GroupsGroupIdMembersOrderPatch(
        groupId: 'g1',
        body: any(named: 'body'),
      ),
    ).thenAnswer((invocation) {
      sent.add(invocation.namedArguments[#body] as MembersOrderJson);
      return first.future;
    });
    await pumpApp(tester, _path);

    for (var i = 0; i < 2; i++) {
      final handle = find.byIcon(Symbols.drag_indicator).first;
      final gesture = await tester.startGesture(tester.getCenter(handle));
      await gesture.moveBy(const Offset(0, 20));
      await tester.pump();
      await gesture.moveBy(const Offset(0, 200));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
    }

    first.complete(_response<Members>(409));
    await tester.pumpAndSettle();
    expect(sent, hasLength(1));
    expect(find.text('並べ替えを保存できませんでした。'), findsOneWidget);
    // 読み直した一覧の順に戻る
    expect(
      tester.getTopLeft(find.text('生徒 一郎')).dy,
      lessThan(tester.getTopLeft(find.text('生徒 二郎')).dy),
    );
  });

  testWidgets('一覧にいない人の編集の URL は、ダイアログを閉じてメンバーの画面に戻る', (tester) async {
    await pumpApp(tester, _path);
    await pumpApp(tester, '$_path/m9/edit');

    expect(find.text('メンバーを編集'), findsNothing);
    expect(currentLocation(), _path);
  });

  Finder nameField() => find.widgetWithText(TextField, '名前');
  Finder saveButton() => find.widgetWithText(TextButton, '保存');

  testWidgets('編集のダイアログで、名前を送る', (tester) async {
    when(
      () => mockApi.apiV1GroupsGroupIdMembersMemberIdPatch(
        groupId: 'g1',
        memberId: 'm2',
        body: any(named: 'body'),
      ),
    ).thenAnswer(
      (_) async =>
          _response(200, const Member(id: 'm2', number: 2, name: '生徒 二子')),
    );
    await pumpApp(tester, _path);

    await tester.tap(find.byTooltip('編集').at(1));
    await tester.pumpAndSettle();
    expect(find.text('メンバーを編集'), findsOneWidget);

    await tester.enterText(nameField(), '生徒 二子');
    await tester.pump();
    await tester.tap(saveButton());
    await tester.pumpAndSettle();

    final body =
        verify(
              () => mockApi.apiV1GroupsGroupIdMembersMemberIdPatch(
                groupId: 'g1',
                memberId: 'm2',
                body: captureAny(named: 'body'),
              ),
            ).captured.single
            as MemberPatchJson;
    expect(body.name, '生徒 二子');
    expect(find.text('メンバーを編集'), findsNothing);
  });

  testWidgets('編集のダイアログの URL に留まる', (tester) async {
    await pumpApp(tester, '$_path/m2/edit');

    expect(currentLocation(), '$_path/m2/edit');
    expect(find.text('メンバーを編集'), findsOneWidget);
  });
}
