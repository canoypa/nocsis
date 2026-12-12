import 'dart:async';

import 'package:chopper/chopper.dart' as chopper;
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nocsis/components/notice_text.dart';
import 'package:nocsis/components/problem_notice.dart';
import 'package:http/http.dart' as http;
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocsis/generated/api_client/api.enums.swagger.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/features/console/members/text_file_provider.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/me.dart';
import 'package:nocsis/providers/auth.dart';
import 'package:nocsis/providers/firebase.dart';
import 'package:nocsis/features/console/members/members_provider.dart';
import 'package:nocsis/core/in_app_navigation.dart';
import 'package:nocsis/routes/router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../helpers/mock_api_client.dart';

chopper.Response<T> _response<T>(int status, [T? body]) =>
    chopper.Response(http.Response('', status), body);

const _path = '/groups/g1/console/member';

void main() {
  late MockApi mockApi;
  late ProviderContainer container;
  TextFile? pickedFile;
  final savedFiles = <TextFile>[];
  late List<Member> members;
  late List<Teacher> teachers;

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
    registerFallbackValue(const SlackLinkPutJson(slackUserId: ''));
    registerFallbackValue(const TeacherCreateJson(name: ''));
    registerFallbackValue(const TeacherPatchJson(name: ''));
    registerFallbackValue(const TeachersDeleteJson(ids: []));
  });

  setUp(() {
    pickedFile = null;
    savedFiles.clear();
    SharedPreferences.setMockInitialValues({});
    mockApi = MockApi();
    givenMembers(['生徒 一郎', '生徒 二郎', '生徒 三郎']);
    teachers = const [Teacher(id: 't1', name: '先生 花子')];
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
    when(() => mockApi.apiV1GroupsGroupIdTeachersGet(groupId: 'g1'))
        .thenAnswer((_) async => _response(200, Teachers(items: teachers)));
    // Slack と連携していないグループ
    when(() => mockApi.apiV1GroupsGroupIdSlackMembersGet(groupId: 'g1'))
        .thenAnswer((_) async => _response<SlackMembers>(409));
    when(() => mockApi.apiV1GroupsGroupIdSlackLinksGet(groupId: 'g1'))
        .thenAnswer((_) async => _response(200, const SlackLinks(items: [])));
    container = ProviderContainer(
      overrides: [
        firebaseAuthProvider.overrideWithValue(
          MockFirebaseAuth(signedIn: true),
        ),
        // モックユーザーのアバターは外部の画像で、テストでは読み込めずに失敗する
        authProvider.overrideWith((ref) => const Stream.empty()),
        // ボタンを出すかを、ログインしている人の権限で決める
        currentUidProvider.overrideWithValue('u1'),
        apiClientProvider.overrideWith((ref) async => mockApi),
        textFilePickerProvider.overrideWithValue(
          ({required accept}) async => pickedFile,
        ),
        textFileSaverProvider.overrideWithValue(savedFiles.add),
      ],
      retry: (_, _) => null,
    );
  });

  tearDown(() => container.dispose());

  Future<void> pumpApp(
    WidgetTester tester,
    String location, {
    bool settle = true,
  }) async {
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
    // 読み込み中は下の一覧のスケルトンが動き続けるので、待たずに返す
    await (settle ? tester.pumpAndSettle() : tester.pump());
  }

  /// CSV で一括追加するダイアログで、このファイルを選んだことにする
  Future<void> loadSheet(WidgetTester tester, String text) async {
    pickedFile = (name: 'メンバー.csv', text: text);
    await tester.tap(find.text('CSV ファイルを選択'));
    await tester.pumpAndSettle();
  }

  String currentLocation() => container
      .read(routerProvider)
      .routeInformationProvider
      .value
      .uri
      .toString();

  /// メンバーの画面を開き、このボタンでダイアログを開く
  Future<void> openDialog(WidgetTester tester, Finder button) async {
    await pumpApp(tester, _path);
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  Finder editMember(String id) => find.descendant(
    of: find.byKey(ValueKey(id)),
    matching: find.byTooltip('編集'),
  );

  /// 先生の編集のボタンは、生徒の編集のボタンの後に並ぶ
  Finder editFirstTeacher() => find.byTooltip('編集').at(members.length);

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

  testWidgets('生徒と先生を読み込めなければ、それぞれの表の場所に問題が発生したと出す', (tester) async {
    when(() => mockApi.apiV1GroupsGroupIdMembersGet(groupId: 'g1'))
        .thenAnswer((_) async => _response<Members>(500));
    when(() => mockApi.apiV1GroupsGroupIdTeachersGet(groupId: 'g1'))
        .thenAnswer((_) async => _response<Teachers>(500));

    await pumpApp(tester, _path);

    expect(
      find.widgetWithText(NoticeText, unexpectedProblemMessage),
      findsNWidgets(2),
    );
  });

  testWidgets('読み込む間も、生徒と先生の表の見出しの行を出す', (tester) async {
    // skeleton の明滅が止まらないと、画面が落ち着くのを待てない
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    when(() => mockApi.apiV1GroupsGroupIdMembersGet(groupId: 'g1'))
        .thenAnswer((_) => Completer<chopper.Response<Members>>().future);
    when(() => mockApi.apiV1GroupsGroupIdTeachersGet(groupId: 'g1'))
        .thenAnswer((_) => Completer<chopper.Response<Teachers>>().future);

    await pumpApp(tester, _path);

    expect(find.text('番号'), findsOneWidget);
    expect(find.text('名前'), findsNWidgets(2));
  });

  testWidgets('追加のダイアログで、名前を送って一覧へ戻る', (tester) async {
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
    await openDialog(tester, find.text('追加').first);
    expect(currentLocation(), '$_path/students/new');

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
    expect(find.text('生徒を追加'), findsNothing);
    expect(currentLocation(), _path);
  });

  testWidgets('CSV で一括追加は、「名前」の列を上から順に送る', (tester) async {
    when(
      () => mockApi.apiV1GroupsGroupIdMembersPost(
        groupId: 'g1',
        body: any(named: 'body'),
      ),
    ).thenAnswer(
      (_) async => _response(
        201,
        const Members(
          items: [
            Member(id: 'm4', number: 4, name: '生徒 四郎'),
            Member(id: 'm5', number: 5, name: '生徒 五郎'),
          ],
        ),
      ),
    );
    await openDialog(tester, find.text('CSV で一括追加'));
    expect(find.text('CSV ファイルを選択'), findsOneWidget);

    await loadSheet(tester, '番号,名前\n1,生徒 四郎\n2,生徒 五郎');

    // 中身が入ったら、ファイルを選ぶ枠は引っ込めて一覧を見せる
    expect(find.text('CSV ファイルを選択'), findsNothing);
    // 今いる3人の続きの番号で見せる
    expect(find.text('4'), findsOneWidget);
    expect(find.text('5'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, '追加'));
    await tester.pumpAndSettle();

    final body =
        verify(
              () => mockApi.apiV1GroupsGroupIdMembersPost(
                groupId: 'g1',
                body: captureAny(named: 'body'),
              ),
            ).captured.single
            as MembersCreateJson;
    expect(body.names, ['生徒 四郎', '生徒 五郎']);
  });

  testWidgets('CSV で一括追加に失敗したら、見出しの直下に出し、同じ表で送り直せる', (tester) async {
    when(
      () => mockApi.apiV1GroupsGroupIdMembersPost(
        groupId: 'g1',
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async => _response<Members>(500));
    await openDialog(tester, find.text('CSV で一括追加'));
    await loadSheet(tester, '名前\n生徒 四郎');

    await tester.tap(find.widgetWithText(FilledButton, '追加'));
    await tester.pumpAndSettle();

    final problem = find.text('問題が発生しました。');
    expect(problem, findsOneWidget);
    expect(
      tester.getBottomLeft(problem).dy,
      lessThan(tester.getTopLeft(find.text('生徒 四郎')).dy),
    );
    final add = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '追加'),
    );
    expect(add.onPressed, isNotNull);
  });

  testWidgets('CSV で追加を送っている間に ← を押しても、失敗したら画面に留まって知らせ、また ← で戻れる', (
    tester,
  ) async {
    final posted = Completer<chopper.Response<Members>>();
    when(
      () => mockApi.apiV1GroupsGroupIdMembersPost(
        groupId: 'g1',
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) => posted.future);
    await openDialog(tester, find.text('CSV で一括追加'));
    await loadSheet(tester, '名前\n生徒 四郎');

    await tester.tap(find.widgetWithText(FilledButton, '追加'));
    await tester.pump();
    await tester.tap(find.byTooltip('戻る'));
    await tester.pump();
    posted.complete(_response<Members>(500));
    await tester.pumpAndSettle();

    expect(currentLocation(), '$_path/students/import');
    expect(find.text('問題が発生しました。'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);

    await tester.tap(find.byTooltip('戻る'));
    await tester.pumpAndSettle();
    expect(currentLocation(), _path);
  });

  testWidgets('CSV で追加を送っている間にブラウザで戻り、追加できたら、一覧に戻ってそこに留まる', (tester) async {
    final posted = Completer<chopper.Response<Members>>();
    when(
      () => mockApi.apiV1GroupsGroupIdMembersPost(
        groupId: 'g1',
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) => posted.future);
    await pumpApp(tester, _path);
    final provider = container.read(routerProvider).routeInformationProvider;
    final beforeOpening = provider.value;
    container
        .read(routerProvider)
        .go('$_path/students/import', extra: openedInApp);
    await tester.pumpAndSettle();
    await loadSheet(tester, '名前\n生徒 四郎');

    await tester.tap(find.widgetWithText(FilledButton, '追加'));
    await tester.pump();
    provider.didPushRouteInformation(beforeOpening);
    await tester.pump();
    posted.complete(
      _response(
        201,
        const Members(
          items: [Member(id: 'm4', number: 4, name: '生徒 四郎')],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(currentLocation(), _path);
  });

  testWidgets('CSV で一括追加は、返った一覧が読めなくても、加わったとして一覧へ戻る', (tester) async {
    when(
      () => mockApi.apiV1GroupsGroupIdMembersPost(
        groupId: 'g1',
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async => _response<Members>(201));
    await openDialog(tester, find.text('CSV で一括追加'));
    await loadSheet(tester, '名前\n生徒 四郎');

    await tester.tap(find.widgetWithText(FilledButton, '追加'));
    await tester.pumpAndSettle();

    expect(currentLocation(), _path);
  });

  testWidgets('CSV で一括追加の画面を URL で開くとその画面に留まり、← で一覧へ戻る', (tester) async {
    await pumpApp(tester, '$_path/students/import');

    expect(currentLocation(), '$_path/students/import');
    expect(find.text('CSV ファイルを選択'), findsOneWidget);

    await tester.tap(find.byTooltip('戻る'));
    await tester.pumpAndSettle();

    expect(currentLocation(), _path);
  });

  testWidgets('生徒を追加できない相手には、CSV で一括追加の画面で 404 を出す', (tester) async {
    when(() => mockApi.apiV1MeGet()).thenAnswer(
      (_) async => _response(
        200,
        Me(
          memberships: [
            Membership(
              group: const MembershipGroup(id: 'g1', name: '3年1組'),
              permissions: Permission.values
                  .where((p) => p != Permission.memberCreate)
                  .toList(),
            ),
          ],
        ),
      ),
    );

    await pumpApp(tester, '$_path/students/import');

    expect(find.text('404: Page not found'), findsOneWidget);
  });

  testWidgets('CSV を渡す前は、選ぶボタンと、ドロップできることを出す', (tester) async {
    await openDialog(tester, find.text('CSV で一括追加'));

    expect(find.text('CSV ファイルを選択'), findsOneWidget);
    // 読む前は押せない
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '追加'))
          .onPressed,
      isNull,
    );
  });

  testWidgets('テンプレートは、名前の見出しだけの CSV', (tester) async {
    await openDialog(tester, find.text('CSV で一括追加'));

    await tester.tap(find.text('テンプレートをダウンロード'));
    await tester.pumpAndSettle();

    expect(savedFiles.single.name, 'メンバー.csv');
    expect(savedFiles.single.text, '名前\r\n');
  });

  /// クリップボードにこの文字を入れておく
  void setClipboard(WidgetTester tester, String text) {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async =>
          call.method == 'Clipboard.getData' ? {'text': text} : null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
  }

  testWidgets('Ctrl+V で、表計算ソフトからコピーした表を読む', (tester) async {
    setClipboard(tester, '名前\n生徒 四郎\n');
    await openDialog(tester, find.text('CSV で一括追加'));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();

    expect(find.text('生徒 四郎'), findsOneWidget);
  });

  testWidgets('「変更」で選んだファイルに入れ替える', (tester) async {
    await openDialog(tester, find.text('CSV で一括追加'));
    await loadSheet(tester, '名前\n生徒 四郎');

    pickedFile = (name: '直したメンバー.csv', text: '名前\n生徒 五郎');
    await tester.tap(find.text('変更'));
    await tester.pumpAndSettle();

    expect(find.text('直したメンバー.csv'), findsOneWidget);
    expect(find.text('生徒 五郎'), findsOneWidget);
    expect(find.text('生徒 四郎'), findsNothing);
  });

  testWidgets('「変更」でファイルを選ばずに閉じたら、今のファイルのまま', (tester) async {
    await openDialog(tester, find.text('CSV で一括追加'));
    await loadSheet(tester, '名前\n生徒 四郎');

    pickedFile = null;
    await tester.tap(find.text('変更'));
    await tester.pumpAndSettle();

    expect(find.text('メンバー.csv'), findsOneWidget);
    expect(find.text('生徒 四郎'), findsOneWidget);
  });

  testWidgets('51文字の名前があれば、追加できない', (tester) async {
    await openDialog(tester, find.text('CSV で一括追加'));

    await loadSheet(tester, '名前\n生徒 四郎\n${'あ' * 51}');

    expect(find.text('名前は50文字までです。'), findsOneWidget);

    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '追加'))
          .onPressed,
      isNull,
    );
  });

  testWidgets('「名前」の列が無ければ、そう出して追加できない', (tester) async {
    await openDialog(tester, find.text('CSV で一括追加'));

    await loadSheet(tester, '番号,生徒\n1,生徒 四郎');

    expect(find.text('「名前」の列がありません。'), findsOneWidget);
    expect(find.text('生徒 四郎'), findsNothing);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '追加'))
          .onPressed,
      isNull,
    );
  });

  testWidgets('見出しだけのファイルなら、名前が入った行が無いと出す', (tester) async {
    await openDialog(tester, find.text('CSV で一括追加'));

    await loadSheet(tester, '名前,Slack アカウント\r\n');

    expect(find.text('「名前」が入った行がありません。'), findsOneWidget);
  });

  testWidgets('削除のモードで選んだ人を、確かめてから削除する', (tester) async {
    when(
      () => mockApi.apiV1GroupsGroupIdMembersDeletePost(
        groupId: 'g1',
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async => _response(200, const Members(items: [])));
    await pumpApp(tester, _path);

    await tester.tap(find.widgetWithText(OutlinedButton, '削除').first);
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
    expect(find.widgetWithText(OutlinedButton, 'CSV で一括追加'), findsOneWidget);
  });

  testWidgets('削除できなければ、ダイアログを閉じずに見出しの直下に知らせる', (tester) async {
    when(
      () => mockApi.apiV1GroupsGroupIdMembersDeletePost(
        groupId: 'g1',
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async => _response<Members>(500));
    await pumpApp(tester, _path);

    await tester.tap(find.widgetWithText(OutlinedButton, '削除').first);
    await tester.pump();
    await tester.tap(find.text('生徒 一郎'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '削除'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, '削除'));
    await tester.pumpAndSettle();

    expect(find.text('1人を削除しますか？'), findsOneWidget);
    expect(find.text(unexpectedProblemMessage), findsOneWidget);
  });

  testWidgets('選んだ後にいなくなった人は、数えず送らない', (tester) async {
    when(
      () => mockApi.apiV1GroupsGroupIdMembersDeletePost(
        groupId: 'g1',
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async => _response(200, const Members(items: [])));
    await pumpApp(tester, _path);

    await tester.tap(find.widgetWithText(OutlinedButton, '削除').first);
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

    await tester.tap(find.widgetWithText(OutlinedButton, '削除').first);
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
          .widget<OutlinedButton>(
            find.widgetWithText(OutlinedButton, '削除').first,
          )
          .onPressed,
      isNull,
    );
  });

  testWidgets('削除のモードはキャンセルで抜け、何も消さない', (tester) async {
    await pumpApp(tester, _path);

    await tester.tap(find.widgetWithText(OutlinedButton, '削除').first);
    await tester.pump();
    await tester.tap(find.byTooltip('キャンセル'));
    await tester.pump();

    expect(find.widgetWithText(OutlinedButton, 'CSV で一括追加'), findsOneWidget);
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

  for (final (direction, handleIndex, offset, move) in [
    ('上', 2, const Offset(0, -2000), ('m3', null)),
    ('下', 0, const Offset(0, 2000), ('m1', 'm3')),
  ]) {
    testWidgets('$directionへ遠くまでドラッグしても、行は一覧の枠に留まり、端へ並べ替える', (tester) async {
      when(
        () => mockApi.apiV1GroupsGroupIdMembersOrderPatch(
          groupId: 'g1',
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => _response(200, const Members(items: [])));
      await pumpApp(tester, _path);
      final list = tester.getRect(find.byType(ReorderableListView));

      final handle = find.byIcon(Symbols.drag_indicator).at(handleIndex);
      final gesture = await tester.startGesture(tester.getCenter(handle));
      await gesture.moveBy(Offset(0, offset.dy.sign * 20));
      await tester.pump();
      await gesture.moveBy(offset);
      await tester.pump();

      // 動かしている行は、元の場所とは別に Overlay へ描かれる
      final dragged = tester.getRect(find.byKey(ValueKey(move.$1)).last);
      expect(dragged.top, greaterThanOrEqualTo(list.top));
      // 末尾に入れるため、末尾の行の下には1行ぶんまで出られる
      expect(dragged.top, lessThanOrEqualTo(list.bottom + 1));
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
      expect(body.moves.map((m) => (m.id, m.after)), [move]);
    });
  }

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
    expect(find.text(unexpectedProblemMessage), findsOneWidget);
    // 読み直した一覧の順に戻る
    expect(
      tester.getTopLeft(find.text('生徒 一郎')).dy,
      lessThan(tester.getTopLeft(find.text('生徒 二郎')).dy),
    );
  });

  Finder nameField() => find.widgetWithText(TextField, '名前');
  Finder slackField() => find.widgetWithText(TextField, 'Slack アカウント');
  Finder saveButton() => find.widgetWithText(TextButton, '保存');

  testWidgets('編集のダイアログで、名前を送って一覧へ戻る', (tester) async {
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
    expect(find.text('生徒を編集'), findsOneWidget);
    expect(currentLocation(), '$_path/students/m2/edit');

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
    expect(find.text('生徒を編集'), findsNothing);
    expect(currentLocation(), _path);
  });

  testWidgets('編集している人がほかの所で消されたら、見つからないと出す', (tester) async {
    await openDialog(tester, editMember('m2'));
    expect(nameField(), findsOneWidget);

    givenMembers(['生徒 一郎']);
    container.invalidate(membersProvider('g1'));
    await tester.pumpAndSettle();

    expect(find.text('生徒が見つかりませんでした。'), findsOneWidget);
    expect(nameField(), findsNothing);
  });

  testWidgets('編集のダイアログを URL で開くと一覧の上に出し、キャンセルで一覧へ戻る', (tester) async {
    await pumpApp(tester, '$_path/students/m2/edit');

    expect(currentLocation(), '$_path/students/m2/edit');
    expect(tester.widget<TextField>(nameField()).controller!.text, '生徒 二郎');

    await tester.tap(find.widgetWithText(TextButton, 'キャンセル'));
    await tester.pumpAndSettle();

    expect(currentLocation(), _path);
    expect(find.text('生徒を編集'), findsNothing);
  });

  testWidgets('生徒を読み込めなければ、編集のダイアログにそう出す', (tester) async {
    when(() => mockApi.apiV1GroupsGroupIdMembersGet(groupId: 'g1'))
        .thenAnswer((_) async => _response<Members>(500));
    await pumpApp(tester, '$_path/students/m2/edit');

    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text(unexpectedProblemMessage),
      ),
      findsOneWidget,
    );
  });

  testWidgets('追加できなかったら、見出しの直下に出してダイアログに留まる', (tester) async {
    when(
      () => mockApi.apiV1GroupsGroupIdMembersPost(
        groupId: 'g1',
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async => _response<Members>(500));
    await pumpApp(tester, '$_path/students/new');

    await tester.enterText(nameField(), '生徒 四郎');
    await tester.pump();
    await tester.tap(find.widgetWithText(TextButton, '追加'));
    await tester.pumpAndSettle();

    final problem = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text('問題が発生しました。'),
    );
    expect(problem, findsOneWidget);
    expect(
      tester.getBottomLeft(problem).dy,
      lessThan(tester.getTopLeft(nameField()).dy),
    );
    expect(currentLocation(), '$_path/students/new');
  });

  for (final (screen, path, permission) in [
    ('追加', 'students/new', Permission.memberCreate),
    ('編集', 'students/m2/edit', Permission.memberUpdate),
  ]) {
    testWidgets('生徒を$screenできない相手には、$screenの URL で 404 を出す', (tester) async {
      when(() => mockApi.apiV1MeGet()).thenAnswer(
        (_) async => _response(
          200,
          Me(
            memberships: [
              Membership(
                group: const MembershipGroup(id: 'g1', name: '3年1組'),
                permissions: Permission.values
                    .where((p) => p != permission)
                    .toList(),
              ),
            ],
          ),
        ),
      );

      await pumpApp(tester, '$_path/$path');

      expect(find.text('404: Page not found'), findsOneWidget);
    });
  }

  for (final (button, finder, permission) in [
    ('追加', find.widgetWithText(FilledButton, '追加'), Permission.memberCreate),
    ('編集', find.byTooltip('編集'), Permission.memberUpdate),
  ]) {
    testWidgets('生徒のダイアログの URL を開けない相手には「$button」を出さない', (tester) async {
      when(() => mockApi.apiV1MeGet()).thenAnswer(
        (_) async => _response(
          200,
          Me(
            memberships: [
              Membership(
                group: const MembershipGroup(id: 'g1', name: '3年1組'),
                permissions: Permission.values
                    .where((p) => p != permission)
                    .toList(),
              ),
            ],
          ),
        ),
      );

      await pumpApp(tester, _path);

      expect(find.text('生徒 一郎'), findsOneWidget);
      expect(finder, findsNothing);
    });
  }

  testWidgets('Slack と連携していなければ、表にも編集にも Slack アカウントを出さない', (tester) async {
    await openDialog(tester, editMember('m2'));

    expect(find.text('Slack アカウント'), findsNothing);
  });

  group('先生', () {
    Finder teacherSection(Finder finder) => find.descendant(
      of: find
          .ancestor(of: find.text('先生'), matching: find.byType(Column))
          .first,
      matching: finder,
    );

    testWidgets('生徒の表の下に、先生を名前で並べる', (tester) async {
      teachers = const [
        Teacher(id: 't1', name: '先生 花子'),
        Teacher(id: 't2', name: '先生 健'),
      ];
      await pumpApp(tester, _path);

      expect(find.text('先生'), findsOneWidget);
      double top(String text) => tester.getCenter(find.text(text)).dy;
      expect(top('生徒 三郎'), lessThan(top('先生 花子')));
      expect(top('先生 花子'), lessThan(top('先生 健')));
    });

    testWidgets('いなければ、まだいないと出し、削除のモードに入れない', (tester) async {
      teachers = const [];
      await pumpApp(tester, _path);

      expect(find.text('まだいません。'), findsOneWidget);
      expect(
        tester
            .widget<OutlinedButton>(
              teacherSection(find.widgetWithText(OutlinedButton, '削除')),
            )
            .onPressed,
        isNull,
      );
    });

    testWidgets('追加のダイアログで、名前を送って一覧へ戻る', (tester) async {
      when(
        () => mockApi.apiV1GroupsGroupIdTeachersPost(
          groupId: 'g1',
          body: any(named: 'body'),
        ),
      ).thenAnswer(
        (_) async => _response(201, const Teacher(id: 't2', name: '先生 健')),
      );
      await pumpApp(tester, _path);

      await tester.tap(teacherSection(find.text('追加')));
      await tester.pumpAndSettle();
      expect(find.text('先生を追加'), findsOneWidget);
      expect(currentLocation(), '$_path/teachers/new');
      await tester.enterText(find.byType(TextField), ' 先生 健 ');
      await tester.pump();
      await tester.tap(find.widgetWithText(TextButton, '追加'));
      await tester.pumpAndSettle();

      final body =
          verify(
                () => mockApi.apiV1GroupsGroupIdTeachersPost(
                  groupId: 'g1',
                  body: captureAny(named: 'body'),
                ),
              ).captured.single
              as TeacherCreateJson;
      expect(body.name, '先生 健');
      expect(find.text('先生を追加'), findsNothing);
      expect(currentLocation(), _path);
    });

    testWidgets('編集のダイアログで、名前を送って一覧へ戻る', (tester) async {
      when(
        () => mockApi.apiV1GroupsGroupIdTeachersTeacherIdPatch(
          groupId: 'g1',
          teacherId: 't1',
          body: any(named: 'body'),
        ),
      ).thenAnswer(
        (_) async => _response(200, const Teacher(id: 't1', name: '先生 花')),
      );
      await pumpApp(tester, _path);

      await tester.tap(teacherSection(find.byTooltip('編集')));
      await tester.pumpAndSettle();
      expect(find.text('先生を編集'), findsOneWidget);
      expect(currentLocation(), '$_path/teachers/t1/edit');
      await tester.enterText(find.widgetWithText(TextField, '名前'), '先生 花');
      await tester.pump();
      await tester.tap(saveButton());
      await tester.pumpAndSettle();

      final body =
          verify(
                () => mockApi.apiV1GroupsGroupIdTeachersTeacherIdPatch(
                  groupId: 'g1',
                  teacherId: 't1',
                  body: captureAny(named: 'body'),
                ),
              ).captured.single
              as TeacherPatchJson;
      expect(body.name, '先生 花');
      expect(find.text('先生を編集'), findsNothing);
      expect(currentLocation(), _path);
    });

    testWidgets('編集のダイアログを URL で開くと一覧の上に出し、キャンセルで一覧へ戻る', (tester) async {
      await pumpApp(tester, '$_path/teachers/t1/edit');

      expect(currentLocation(), '$_path/teachers/t1/edit');
      expect(
        tester
            .widget<TextField>(find.widgetWithText(TextField, '名前'))
            .controller!
            .text,
        '先生 花子',
      );

      await tester.tap(find.widgetWithText(TextButton, 'キャンセル'));
      await tester.pumpAndSettle();

      expect(currentLocation(), _path);
      expect(find.text('先生を編集'), findsNothing);
    });

    testWidgets('編集のダイアログを URL で開いても、読み込めたら欄にフォーカスを入れる', (tester) async {
      final loaded = Completer<chopper.Response<Teachers>>();
      when(() => mockApi.apiV1GroupsGroupIdTeachersGet(groupId: 'g1'))
          .thenAnswer((_) => loaded.future);
      await pumpApp(tester, '$_path/teachers/t1/edit', settle: false);

      loaded.complete(_response(200, Teachers(items: teachers)));
      await tester.pumpAndSettle();

      final field = tester.widget<EditableText>(
        find.descendant(
          of: find.byType(TextField),
          matching: find.byType(EditableText),
        ),
      );
      expect(field.focusNode.hasFocus, isTrue);
    });

    testWidgets('いない先生の編集のダイアログは、見つからないと出す', (tester) async {
      await pumpApp(tester, '$_path/teachers/gone/edit');

      expect(find.text('先生が見つかりませんでした。'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
    });

    testWidgets('先生を読み込めなければ、編集のダイアログにそう出す', (tester) async {
      when(() => mockApi.apiV1GroupsGroupIdTeachersGet(groupId: 'g1'))
          .thenAnswer((_) async => _response<Teachers>(500));
      await pumpApp(tester, '$_path/teachers/t1/edit');

      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text(unexpectedProblemMessage),
        ),
        findsOneWidget,
      );
    });

    testWidgets('追加できなかったら、見出しの直下に出してそこへフォーカスを移し、ダイアログに留まる', (tester) async {
      when(
        () => mockApi.apiV1GroupsGroupIdTeachersPost(
          groupId: 'g1',
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => _response<Teacher>(500));
      await pumpApp(tester, '$_path/teachers/new');

      await tester.enterText(find.byType(TextField), '先生 健');
      await tester.pump();
      await tester.tap(find.widgetWithText(TextButton, '追加'));
      await tester.pumpAndSettle();

      final problem = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('問題が発生しました。'),
      );
      expect(problem, findsOneWidget);
      expect(currentLocation(), '$_path/teachers/new');
      // どの欄のエラーにも読めないよう、欄より上に出す
      expect(
        tester.getBottomLeft(problem).dy,
        lessThan(tester.getTopLeft(find.byType(TextField).first).dy),
      );
      final focused = tester.binding.focusManager.primaryFocus!.context!;
      expect(
        find.descendant(
          of: find.byWidget(focused.widget),
          matching: find.text('問題が発生しました。'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('追加を送っている間にブラウザで戻り、追加できたら、一覧に戻ってそこに留まる', (tester) async {
      final response = Completer<chopper.Response<Teacher>>();
      when(
        () => mockApi.apiV1GroupsGroupIdTeachersPost(
          groupId: 'g1',
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) => response.future);
      await pumpApp(tester, _path);
      final provider = container.read(routerProvider).routeInformationProvider;
      final beforeOpening = provider.value;
      container
          .read(routerProvider)
          .go('$_path/teachers/new', extra: openedInApp);
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), '先生 健');
      await tester.pump();
      await tester.tap(find.widgetWithText(TextButton, '追加'));
      await tester.pump();
      provider.didPushRouteInformation(beforeOpening);
      await tester.pump();
      response.complete(_response(200, const Teacher(id: 't9', name: '先生 健')));
      await tester.pumpAndSettle();

      expect(currentLocation(), _path);
      expect(find.text('生徒'), findsWidgets);
    });

    testWidgets('追加を送っている間に Esc で閉じようとしても、追加できなかったらダイアログに留まって知らせる', (
      tester,
    ) async {
      final response = Completer<chopper.Response<Teacher>>();
      when(
        () => mockApi.apiV1GroupsGroupIdTeachersPost(
          groupId: 'g1',
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) => response.future);
      await pumpApp(tester, '$_path/teachers/new');

      await tester.enterText(find.byType(TextField), '先生 健');
      await tester.pump();
      await tester.tap(find.widgetWithText(TextButton, '追加'));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      response.complete(_response<Teacher>(500));
      await tester.pumpAndSettle();

      expect(currentLocation(), '$_path/teachers/new');
      expect(find.text('問題が発生しました。'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('名前を変えるまでは、編集のダイアログで保存できない', (tester) async {
      await pumpApp(tester, '$_path/teachers/t1/edit');
      expect(tester.widget<TextButton>(saveButton()).onPressed, isNull);
      await tester.enterText(find.widgetWithText(TextField, '名前'), '先生 花');
      await tester.pump();
      expect(tester.widget<TextButton>(saveButton()).onPressed, isNotNull);
    });

    for (final (screen, path, permission) in [
      ('追加', 'teachers/new', Permission.memberCreate),
      ('編集', 'teachers/t1/edit', Permission.memberUpdate),
    ]) {
      testWidgets('先生を$screenできない相手には、$screenの URL で 404 を出す', (tester) async {
        when(() => mockApi.apiV1MeGet()).thenAnswer(
          (_) async => _response(
            200,
            Me(
              memberships: [
                Membership(
                  group: const MembershipGroup(id: 'g1', name: '3年1組'),
                  permissions: Permission.values
                      .where((p) => p != permission)
                      .toList(),
                ),
              ],
            ),
          ),
        );

        await pumpApp(tester, '$_path/$path');

        expect(find.text('404: Page not found'), findsOneWidget);
      });
    }

    for (final (button, finder, permission) in [
      ('追加', find.text('追加'), Permission.memberCreate),
      ('編集', find.byTooltip('編集'), Permission.memberUpdate),
    ]) {
      testWidgets('先生のダイアログの URL を開けない相手には「$button」を出さない', (tester) async {
        when(() => mockApi.apiV1MeGet()).thenAnswer(
          (_) async => _response(
            200,
            Me(
              memberships: [
                Membership(
                  group: const MembershipGroup(id: 'g1', name: '3年1組'),
                  permissions: Permission.values
                      .where((p) => p != permission)
                      .toList(),
                ),
              ],
            ),
          ),
        );

        await pumpApp(tester, _path);

        expect(find.text('先生 花子'), findsOneWidget);
        expect(teacherSection(finder), findsNothing);
      });
    }

    testWidgets('削除のモードで選んだ先生を、確かめてから削除する。生徒の選択とは別', (tester) async {
      teachers = const [
        Teacher(id: 't1', name: '先生 花子'),
        Teacher(id: 't2', name: '先生 健'),
      ];
      when(
        () => mockApi.apiV1GroupsGroupIdTeachersDeletePost(
          groupId: 'g1',
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => _response(200, const Teachers(items: [])));
      await pumpApp(tester, _path);

      await tester.tap(
        teacherSection(find.widgetWithText(OutlinedButton, '削除')),
      );
      await tester.pump();
      // 生徒の区画は、削除のモードに入らない
      expect(find.widgetWithText(OutlinedButton, 'CSV で一括追加'), findsOneWidget);
      await tester.tap(find.text('先生 健'));
      await tester.pump();
      expect(find.text('1人を選択中'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, '削除'));
      await tester.pumpAndSettle();
      expect(find.text('1人を削除しますか？'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, '削除'));
      await tester.pumpAndSettle();

      final body =
          verify(
                () => mockApi.apiV1GroupsGroupIdTeachersDeletePost(
                  groupId: 'g1',
                  body: captureAny(named: 'body'),
                ),
              ).captured.single
              as TeachersDeleteJson;
      expect(body.ids, ['t2']);
      verifyNever(
        () => mockApi.apiV1GroupsGroupIdMembersDeletePost(
          groupId: any(named: 'groupId'),
          body: any(named: 'body'),
        ),
      );
    });
  });

  group('Slack', () {
    // 生徒 一郎 (m1) には U1 を設定してある
    void givenSlackMembers({required bool listable}) {
      when(() => mockApi.apiV1GroupsGroupIdSlackMembersGet(groupId: 'g1'))
          .thenAnswer(
            (_) async => _response(
              200,
              SlackMembers(
                listable: listable,
                items: [
                  if (listable) ...const [
                    SlackMember(
                      slackUserId: 'U1',
                      displayName: 'いち',
                      realName: 'いちろう',
                    ),
                    SlackMember(
                      slackUserId: 'U3',
                      displayName: 'じろ',
                      realName: 'じろう',
                    ),
                  ],
                ],
              ),
            ),
          );
    }

    void givenPut(String memberId) {
      when(
        () => mockApi.apiV1GroupsGroupIdSlackLinksMemberIdPut(
          groupId: 'g1',
          memberId: memberId,
          body: any(named: 'body'),
        ),
      ).thenAnswer(
        (_) async =>
            _response(200, SlackLink(memberId: memberId, slackUserId: 'U0')),
      );
    }

    String putSlackUserId(String memberId) =>
        (verify(
                  () => mockApi.apiV1GroupsGroupIdSlackLinksMemberIdPut(
                    groupId: 'g1',
                    memberId: memberId,
                    body: captureAny(named: 'body'),
                  ),
                ).captured.single
                as SlackLinkPutJson)
            .slackUserId;

    setUp(() {
      givenSlackMembers(listable: true);
      when(() => mockApi.apiV1GroupsGroupIdSlackLinksGet(groupId: 'g1'))
          .thenAnswer(
            (_) async => _response(
              200,
              const SlackLinks(
                items: [SlackLink(memberId: 'm1', slackUserId: 'U1')],
              ),
            ),
          );
    });

    testWidgets('表に、設定したアカウントを @表示名で出す', (tester) async {
      await pumpApp(tester, _path);

      // 生徒と先生の表の見出し
      expect(find.text('Slack アカウント'), findsNWidgets(2));
      expect(find.text('@いち'), findsOneWidget);
    });

    testWidgets('狭い画面では、表に出さず、編集で見る', (tester) async {
      await pumpApp(tester, _path);
      tester.view.physicalSize = const Size(400, 900);
      await tester.pumpAndSettle();

      expect(find.text('Slack アカウント'), findsNothing);
      expect(find.text('@いち'), findsNothing);

      await tester.tap(find.byTooltip('編集').first);
      await tester.pumpAndSettle();
      expect(slackField(), findsOneWidget);
      expect(tester.widget<TextField>(slackField()).controller!.text, '@いち');
    });

    testWidgets('編集で名前から探して選ぶと、そのアカウントを設定する', (tester) async {
      givenPut('m2');
      await openDialog(tester, editMember('m2'));

      await tester.enterText(slackField(), 'じろ');
      await tester.pumpAndSettle();
      await tester.tap(find.text('@じろ'));
      await tester.pumpAndSettle();
      await tester.tap(saveButton());
      await tester.pumpAndSettle();

      expect(putSlackUserId('m2'), 'U3');
      verifyNever(
        () => mockApi.apiV1GroupsGroupIdMembersMemberIdPatch(
          groupId: any(named: 'groupId'),
          memberId: any(named: 'memberId'),
          body: any(named: 'body'),
        ),
      );
    });

    testWidgets('一覧にないメンバー ID も、入れればそのまま設定する', (tester) async {
      givenPut('m2');
      await openDialog(tester, editMember('m2'));

      await tester.enterText(slackField(), 'U9');
      await tester.pumpAndSettle();
      await tester.tap(saveButton());
      await tester.pumpAndSettle();

      expect(putSlackUserId('m2'), 'U9');
    });

    testWidgets('名前でも ID でもない入力では、保存できない', (tester) async {
      await openDialog(tester, editMember('m2'));

      await tester.enterText(slackField(), 'だれか');
      await tester.pumpAndSettle();

      expect(tester.widget<TextButton>(saveButton()).onPressed, isNull);
    });

    testWidgets('欄を空にすると、設定を外す', (tester) async {
      when(
        () => mockApi.apiV1GroupsGroupIdSlackLinksMemberIdDelete(
          groupId: 'g1',
          memberId: 'm1',
        ),
      ).thenAnswer((_) async => _response<dynamic>(204));
      await openDialog(tester, editMember('m1'));

      await tester.tap(find.byTooltip('消す'));
      await tester.pumpAndSettle();
      await tester.tap(saveButton());
      await tester.pumpAndSettle();

      verify(
        () => mockApi.apiV1GroupsGroupIdSlackLinksMemberIdDelete(
          groupId: 'g1',
          memberId: 'm1',
        ),
      ).called(1);
    });

    testWidgets('保存を送っている間に Esc で閉じようとしても、Slack アカウントまで保存してから閉じる', (
      tester,
    ) async {
      final patched = Completer<chopper.Response<Member>>();
      when(
        () => mockApi.apiV1GroupsGroupIdMembersMemberIdPatch(
          groupId: 'g1',
          memberId: 'm1',
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) => patched.future);
      when(
        () => mockApi.apiV1GroupsGroupIdSlackLinksMemberIdDelete(
          groupId: 'g1',
          memberId: 'm1',
        ),
      ).thenAnswer((_) async => _response<dynamic>(204));
      await openDialog(tester, editMember('m1'));

      await tester.enterText(nameField(), '生徒 一子');
      await tester.tap(find.byTooltip('消す'));
      await tester.pumpAndSettle();
      await tester.tap(saveButton());
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      // 結果が出るまで閉じない
      expect(saveButton(), findsOneWidget);

      patched.complete(
        _response(200, const Member(id: 'm1', number: 1, name: '生徒 一子')),
      );
      await tester.pumpAndSettle();

      verify(
        () => mockApi.apiV1GroupsGroupIdSlackLinksMemberIdDelete(
          groupId: 'g1',
          memberId: 'm1',
        ),
      ).called(1);
      expect(saveButton(), findsNothing);
      expect(find.text('問題が発生しました。'), findsNothing);
    });

    testWidgets('ほかの生徒に設定したアカウントは、選べない', (tester) async {
      await openDialog(tester, editMember('m2'));

      await tester.enterText(slackField(), 'いち');
      await tester.pumpAndSettle();
      final option = tester.widget<ListTile>(
        find.widgetWithText(ListTile, '@いち'),
      );
      expect(option.enabled, isFalse);
      expect(find.text('いちろう・生徒 一郎さんに設定済み'), findsOneWidget);

      // ID で入れても保存できない
      await tester.enterText(slackField(), 'U1');
      await tester.pumpAndSettle();
      expect(find.text('生徒 一郎さんに設定済みです。'), findsOneWidget);
      expect(tester.widget<TextButton>(saveButton()).onPressed, isNull);
    });

    testWidgets('生徒に設定したアカウントは、先生にも選べない', (tester) async {
      await openDialog(tester, editFirstTeacher());

      await tester.enterText(slackField(), 'U1');
      await tester.pumpAndSettle();

      expect(find.text('生徒 一郎さんに設定済みです。'), findsOneWidget);
      expect(tester.widget<TextButton>(saveButton()).onPressed, isNull);
    });

    testWidgets('先生に設定したアカウントは、生徒にも選べない', (tester) async {
      when(() => mockApi.apiV1GroupsGroupIdSlackLinksGet(groupId: 'g1'))
          .thenAnswer(
            (_) async => _response(
              200,
              const SlackLinks(
                items: [SlackLink(memberId: 't1', slackUserId: 'U3')],
              ),
            ),
          );
      await openDialog(tester, editMember('m2'));

      await tester.enterText(slackField(), 'U3');
      await tester.pumpAndSettle();

      expect(find.text('先生 花子さんに設定済みです。'), findsOneWidget);
    });

    testWidgets('メンバーから消した生徒に設定してあったアカウントは、選べる', (tester) async {
      // 消した生徒の結びつけはサーバーでも消えるが、読み直す前の一覧には残っている
      when(() => mockApi.apiV1GroupsGroupIdSlackLinksGet(groupId: 'g1'))
          .thenAnswer(
            (_) async => _response(
              200,
              const SlackLinks(
                items: [SlackLink(memberId: 'gone', slackUserId: 'U3')],
              ),
            ),
          );
      await openDialog(tester, editMember('m2'));

      await tester.enterText(slackField(), 'U3');
      await tester.pumpAndSettle();

      expect(find.textContaining('設定済み'), findsNothing);
      expect(tester.widget<TextButton>(saveButton()).onPressed, isNotNull);
    });

    testWidgets('候補の表示と同じ文字を打てば、その人を設定する', (tester) async {
      givenPut('m2');
      await openDialog(tester, editMember('m2'));

      await tester.enterText(slackField(), '@じろ');
      await tester.pumpAndSettle();
      await tester.tap(saveButton());
      await tester.pumpAndSettle();

      expect(putSlackUserId('m2'), 'U3');
    });

    testWidgets('追加のダイアログでも、加えた生徒に設定する', (tester) async {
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
      givenPut('m4');
      await openDialog(tester, find.text('追加').first);

      await tester.enterText(nameField(), '生徒 四郎');
      // ID でも探せる
      await tester.enterText(slackField(), 'U3');
      await tester.pumpAndSettle();
      await tester.tap(find.text('@じろ'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, '追加'));
      await tester.pumpAndSettle();

      expect(putSlackUserId('m4'), 'U3');
    });

    testWidgets('一覧を読めないトークンでも、表に ID を出し、ID で設定する', (tester) async {
      givenSlackMembers(listable: false);
      givenPut('m2');
      await pumpApp(tester, _path);

      expect(find.text('U1'), findsOneWidget);

      await tester.tap(find.byTooltip('編集').at(1));
      await tester.pumpAndSettle();
      await tester.enterText(slackField(), 'U9');
      await tester.pumpAndSettle();
      await tester.tap(saveButton());
      await tester.pumpAndSettle();

      expect(putSlackUserId('m2'), 'U9');
    });

    testWidgets('Slack の人の一覧を読めなくても、表に ID を出し、ID で設定する', (tester) async {
      when(() => mockApi.apiV1GroupsGroupIdSlackMembersGet(groupId: 'g1'))
          .thenAnswer((_) async => _response<SlackMembers>(502));
      givenPut('m2');
      await pumpApp(tester, _path);

      expect(find.text('U1'), findsOneWidget);

      await tester.tap(find.byTooltip('編集').at(1));
      await tester.pumpAndSettle();
      await tester.enterText(slackField(), 'U9');
      await tester.pumpAndSettle();
      await tester.tap(saveButton());
      await tester.pumpAndSettle();

      expect(putSlackUserId('m2'), 'U9');
    });

    testWidgets('CSV の「Slack アカウント」の列を読み、加えた生徒に設定する', (tester) async {
      when(
        () => mockApi.apiV1GroupsGroupIdMembersPost(
          groupId: 'g1',
          body: any(named: 'body'),
        ),
      ).thenAnswer(
        (_) async => _response(
          201,
          const Members(
            items: [
              Member(id: 'm4', number: 4, name: '生徒 四郎'),
              Member(id: 'm5', number: 5, name: '生徒 五郎'),
            ],
          ),
        ),
      );
      givenPut('m4');
      await openDialog(tester, find.text('CSV で一括追加'));

      await loadSheet(tester, 'Slack アカウント,名前\nU3,生徒 四郎\n,生徒 五郎');
      // 取り込む前に、Slack での見え方で見せる
      expect(find.text('@じろ'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, '追加'));
      await tester.pumpAndSettle();

      expect(putSlackUserId('m4'), 'U3');
      verifyNever(
        () => mockApi.apiV1GroupsGroupIdSlackLinksMemberIdPut(
          groupId: 'g1',
          memberId: 'm5',
          body: any(named: 'body'),
        ),
      );
    });

    testWidgets('CSV で追加を送っている間に ← を押しても、Slack アカウントまで設定してから一覧へ戻る', (
      tester,
    ) async {
      final posted = Completer<chopper.Response<Members>>();
      when(
        () => mockApi.apiV1GroupsGroupIdMembersPost(
          groupId: 'g1',
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) => posted.future);
      givenPut('m4');
      await openDialog(tester, find.text('CSV で一括追加'));

      await loadSheet(tester, 'Slack アカウント,名前\nU3,生徒 四郎');
      await tester.tap(find.widgetWithText(FilledButton, '追加'));
      await tester.pump();
      await tester.tap(find.byTooltip('戻る'));
      await tester.pumpAndSettle();
      // 結果が出るまで離れない
      expect(currentLocation(), '$_path/students/import');

      posted.complete(
        _response(
          201,
          const Members(
            items: [Member(id: 'm4', number: 4, name: '生徒 四郎')],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(putSlackUserId('m4'), 'U3');
      expect(currentLocation(), _path);
    });

    testWidgets('CSV に @表示名で書いた Slack アカウントも、その人に設定する', (tester) async {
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
      givenPut('m4');
      await openDialog(tester, find.text('CSV で一括追加'));

      await loadSheet(tester, '名前,Slack アカウント\n生徒 四郎,@じろ');
      await tester.tap(find.widgetWithText(FilledButton, '追加'));
      await tester.pumpAndSettle();

      expect(putSlackUserId('m4'), 'U3');
    });

    testWidgets('CSV で生徒を加えた後は、Slack アカウントを保存できなくても閉じる', (tester) async {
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
      when(
        () => mockApi.apiV1GroupsGroupIdSlackLinksMemberIdPut(
          groupId: 'g1',
          memberId: 'm4',
          body: any(named: 'body'),
        ),
      ).thenThrow(Exception('network'));
      await openDialog(tester, find.text('CSV で一括追加'));

      await loadSheet(tester, '名前,Slack アカウント\n生徒 四郎,U3');
      await tester.tap(find.widgetWithText(FilledButton, '追加'));
      await tester.pumpAndSettle();

      // 送り直すと同じ生徒を2回加えてしまうので、失敗を出して残らない
      expect(find.text('変更'), findsNothing);
      expect(find.text('追加できませんでした。'), findsNothing);
    });

    testWidgets('「追加」を押してから閉じるまで、追加するメンバーの番号もエラーも変えない', (tester) async {
      const added = [
        Member(id: 'm4', number: 4, name: '生徒 四郎'),
        Member(id: 'm5', number: 5, name: '生徒 五郎'),
      ];
      when(
        () => mockApi.apiV1GroupsGroupIdMembersPost(
          groupId: 'g1',
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async {
        members = [...members, ...added];
        return _response(201, const Members(items: added));
      });
      when(
        () => mockApi.apiV1GroupsGroupIdSlackLinksMemberIdPut(
          groupId: 'g1',
          memberId: 'm4',
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async {
        when(() => mockApi.apiV1GroupsGroupIdSlackLinksGet(groupId: 'g1'))
            .thenAnswer(
              (_) async => _response(
                200,
                const SlackLinks(
                  items: [
                    SlackLink(memberId: 'm1', slackUserId: 'U1'),
                    SlackLink(memberId: 'm4', slackUserId: 'U3'),
                  ],
                ),
              ),
            );
        return _response(
          200,
          const SlackLink(memberId: 'm4', slackUserId: 'U3'),
        );
      });
      final saving = Completer<chopper.Response<SlackLink>>();
      when(
        () => mockApi.apiV1GroupsGroupIdSlackLinksMemberIdPut(
          groupId: 'g1',
          memberId: 'm5',
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) => saving.future);
      await openDialog(tester, find.text('CSV で一括追加'));

      await loadSheet(tester, '名前,Slack アカウント\n生徒 四郎,U3\n生徒 五郎,U9');
      expect(find.text('4'), findsOneWidget);
      expect(find.text('5'), findsOneWidget);

      // 生徒はメンバーに加わり、1人目の Slack アカウントも保存したが、2人目を保存している間はまだ離れない
      await tester.tap(find.widgetWithText(FilledButton, '追加'));
      await tester.pumpAndSettle();

      expect(currentLocation(), '$_path/students/import');
      expect(find.text('4'), findsOneWidget);
      expect(find.text('5'), findsOneWidget);
      expect(find.textContaining('エラー'), findsNothing);

      saving.complete(
        _response(200, const SlackLink(memberId: 'm5', slackUserId: 'U9')),
      );
      await tester.pumpAndSettle();
    });

    testWidgets('テンプレートに、連携の見出しも入れる', (tester) async {
      await openDialog(tester, find.text('CSV で一括追加'));

      await tester.tap(find.text('テンプレートをダウンロード'));
      await tester.pumpAndSettle();

      expect(savedFiles.single.text, '名前,Slack アカウント\r\n');
    });

    for (final (value, problem) in [
      ('@たなか', 'が見つかりません。'),
      ('U1', 'は生徒 一郎さんに設定済みです。'),
    ]) {
      testWidgets('CSV の「Slack アカウント」が「$problem」なら、追加できない', (tester) async {
        await openDialog(tester, find.text('CSV で一括追加'));

        await loadSheet(tester, '名前,Slack アカウント\n生徒 四郎,$value');

        expect(find.text('Slack アカウント「$value」$problem'), findsOneWidget);
        // 理由はその行にだけ出し、欄の下には重ねて出さない
        expect(find.textContaining('使えない値'), findsNothing);
        expect(
          tester
              .widget<FilledButton>(find.widgetWithText(FilledButton, '追加'))
              .onPressed,
          isNull,
        );
      });
    }

    testWidgets('設定済みの人を読み終える前に入れた CSV も、読み終えたら確かめ直す', (tester) async {
      final links = Completer<chopper.Response<SlackLinks>>();
      when(() => mockApi.apiV1GroupsGroupIdSlackLinksGet(groupId: 'g1'))
          .thenAnswer((_) => links.future);
      await openDialog(tester, find.text('CSV で一括追加'));

      await loadSheet(tester, '名前,Slack アカウント\n生徒 四郎,U1');
      links.complete(
        _response(
          200,
          const SlackLinks(
            items: [SlackLink(memberId: 'm1', slackUserId: 'U1')],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Slack アカウント「U1」は生徒 一郎さんに設定済みです。'), findsOneWidget);
    });

    testWidgets('CSV を読んだら、ファイル名と、追加する人数と、直すところを出す', (tester) async {
      await openDialog(tester, find.text('CSV で一括追加'));

      await loadSheet(tester, '名前,Slack アカウント\n生徒 四郎,U3\n\n生徒 五郎,いち');

      expect(find.text('メンバー.csv'), findsOneWidget);
      expect(find.text('追加するメンバー（2人）'), findsOneWidget);
      expect(find.text('エラー（1件）'), findsOneWidget);
      // 直すのは先生の表なので、空の行も数えた表の行で示す
      expect(find.text('行 4'), findsOneWidget);
    });

    testWidgets('CSV で同じ Slack アカウントが2行にあれば、追加できない', (tester) async {
      await openDialog(tester, find.text('CSV で一括追加'));

      await loadSheet(tester, '名前,Slack アカウント\n生徒 四郎,U3\n生徒 五郎,U3');

      // どちらを直すかは先生が決めるので、両方の行を挙げる
      expect(find.text('Slack アカウント「U3」が重複しています。'), findsNWidgets(2));
    });

    testWidgets('設定済みの Slack アカウントを読めなければ、列を捨てずに追加を止める', (tester) async {
      when(() => mockApi.apiV1GroupsGroupIdSlackLinksGet(groupId: 'g1'))
          .thenAnswer((_) async => _response<SlackLinks>(502));
      await openDialog(tester, find.text('CSV で一括追加'));

      await loadSheet(tester, '名前,Slack アカウント\n生徒 四郎,U3');

      expect(
        find.widgetWithText(NoticeText, unexpectedProblemMessage),
        findsOneWidget,
      );
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '追加'))
            .onPressed,
        isNull,
      );
    });
  });
}
