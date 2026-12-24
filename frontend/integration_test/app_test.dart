import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:integration_test/integration_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:nocsis/features/console/displays/register/code_field.dart';
import 'package:nocsis/features/console/members/members_provider.dart';
import 'package:nocsis/features/console/members/slack_provider.dart';
import 'package:nocsis/generated/api_client/api.swagger.dart';
import 'package:nocsis/features/settings/auth_time_provider.dart';
import 'package:nocsis/features/settings/google_account_picker_loaded_provider.dart';
import 'package:nocsis/features/settings/google_account_token_provider.dart';
import 'package:nocsis/firebase_environment.dart';
import 'package:nocsis/main.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/routes/router.dart';

// backend/scripts/seed.ts がエミュレータに作るデータと、backend/e2e/fake_external_apis.ts が
// 返す偽の予定。seed のグループの Slack の連携は backend/e2e/register_slack.ts が登録する。
const _email = 'member@example.com';
const _password = 'e2e-password';
const _groupId = 'test_group';
const _student = 'テスト 太郎';
const _className = 'E2E 国語';
const _eventName = 'E2E 遠足';
const _slackUserId = 'UE2E0001';
const _slackHandle = '@E2E 一郎';
const _googleAccessToken = 'e2e-google-access-token';
const _googleEmail = 'google@example.com';

/// pumpAndSettle を使わない。時計とアニメーションが常に動いていて落ち着かない。
Future<void> pumpUntilFound(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(seconds: 30),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    await tester.pump(const Duration(milliseconds: 200));
    if (finder.evaluate().isNotEmpty) {
      return;
    }
  }
  throw TestFailure('$finder が $timeout 以内に見つかりませんでした');
}

Future<void> pumpUntilGone(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(seconds: 30),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    await tester.pump(const Duration(milliseconds: 200));
    if (finder.evaluate().isEmpty) {
      return;
    }
  }
  throw TestFailure('$finder が $timeout 以内に消えませんでした');
}

Future<void> pumpUntil(
  WidgetTester tester,
  bool Function() condition,
  String description, {
  Duration timeout = const Duration(seconds: 30),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    await tester.pump(const Duration(milliseconds: 200));
    if (condition()) {
      return;
    }
  }
  throw TestFailure('$timeout 以内に$descriptionになりませんでした');
}

/// 教室ディスプレイにする端末と同じく、匿名のアカウントで登録のコードを出す。
/// アプリは管理者でサインインしたままにしておくため、アプリの外から出す
Future<String> issuePairingCode() async {
  final signUp = await http.post(
    Uri.parse(
      'http://localhost:9099/identitytoolkit.googleapis.com/v1/accounts:signUp?key=${firebaseOptions.apiKey}',
    ),
    headers: {'content-type': 'application/json'},
    body: jsonEncode({'returnSecureToken': true}),
  );
  if (signUp.statusCode != 200) {
    throw TestFailure('匿名でサインインできませんでした: ${signUp.body}');
  }
  final idToken = (jsonDecode(signUp.body) as Map)['idToken'] as String;
  final pairing = await http.post(
    Uri.parse(
      '${const String.fromEnvironment('API_BASE_URL')}/api/v1/display-pairings',
    ),
    headers: {'authorization': 'Bearer $idToken'},
  );
  if (pairing.statusCode ~/ 100 != 2) {
    throw TestFailure('コードを出せませんでした: ${pairing.statusCode} ${pairing.body}');
  }
  return (jsonDecode(pairing.body) as Map)['code'] as String;
}

Finder inDialog(Finder finder) =>
    find.descendant(of: find.byType(AlertDialog), matching: finder);

/// ログイン画面は Google のポップアップしか持たず、ブラウザ自動操作では通せない。
Future<void> signIn() async {
  try {
    await FirebaseAuth.instance.signInWithEmailAndPassword(
      email: _email,
      password: _password,
    );
  } on FirebaseException catch (e) {
    // profile ビルドは例外の型名が minify され、そのまま投げると原因が読めない。
    throw TestFailure('ログインに失敗しました: ${e.code} ${e.message}');
  }
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await Firebase.initializeApp(options: firebaseOptions);
    await FirebaseAuth.instance.useAuthEmulator('localhost', 9099);
    await initializeDateFormatting('ja_JP');
    await signIn();
  });

  late ProviderContainer container;

  setUp(() {
    container = ProviderContainer(
      overrides: [
        // Google のアカウント選択はポップアップで、ブラウザ自動操作では通せない。
        // backend/e2e/fake_external_apis.ts がこのトークンを受け付ける
        googleAccountPickerLoadedProvider.overrideWith((ref) async {}),
        pickGoogleAccountTokenProvider.overrideWithValue(
          () async => _googleAccessToken,
        ),
      ],
    );
    addTearDown(container.dispose);
  });

  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const MyApp()),
    );
  }

  // 失敗の中身は FlutterErrorDetails の toString では運ばない。profile ビルドではそれが空か
  // minify された型名になり、driver 側で原因が読めない。
  void e2eTest(String description, WidgetTesterCallback body) {
    testWidgets(description, (tester) async {
      try {
        await body(tester);
      } catch (e, s) {
        final texts = tester
            .widgetList<RichText>(find.byType(RichText))
            .map((w) => w.text.toPlainText())
            .where((t) => t.trim().isNotEmpty)
            .toList();
        (binding.reportData ??= {})[description] = {
          'error': e is TestFailure ? e.message : '$e',
          'stack': '$s',
          'location': container
              .read(routerProvider)
              .routeInformationProvider
              .value
              .uri
              .toString(),
          'texts': texts,
        };
        rethrow;
      }
    });
  }

  // integration_test の binding は入力の差し替えを登録しないので、enterText の前に自分で登録する
  void registerTextInput(WidgetTester tester) {
    tester.testTextInput.register();
    addTearDown(tester.testTextInput.unregister);
  }

  e2eTest('トップを開くと参加しているグループの今日の授業とイベントが出る', (tester) async {
    await pumpApp(tester);

    await pumpUntilFound(tester, find.text(_className));
    await pumpUntilFound(tester, find.text(_eventName));
    expect(
      container.read(routerProvider).routeInformationProvider.value.uri.path,
      '/groups/$_groupId',
    );
  });

  e2eTest('教室画面に日直・授業・天気が出る', (tester) async {
    await pumpApp(tester);
    container.read(routerProvider).go('/groups/$_groupId/classroom');

    await pumpUntilFound(tester, find.text(_student));
    await pumpUntilFound(tester, find.text(_className));
    await pumpUntilFound(tester, find.text('℃'));
  });

  /// 日直を変えるテストが使う日。seed の生徒の今日の日直は教室画面のテストが読むので、明日を変える
  DateTime tomorrow() {
    final now = DateTime.now().toUtc().add(const Duration(hours: 9));
    return DateTime(now.year, now.month, now.day + 1);
  }

  /// 途中で落ちても、加えた変更と決まりを残さない
  Future<void> clearDayduty() async {
    final client = await container.read(apiClientProvider.future);
    final format = DateFormat('yyyy-MM-dd');
    final start = tomorrow();
    final days = (await client.apiV1GroupsGroupIdDaydutyDaysGet(
      groupId: _groupId,
      from: format.format(start),
      to: format.format(DateTime(start.year, start.month, start.day + 13)),
    )).body?.days;
    final recordIds = {
      for (final day in days ?? const <DaydutyDays$Days$Item>[])
        for (final event in day.events) ?event.recordId,
    };
    for (final recordId in recordIds) {
      await client.apiV1GroupsGroupIdDaydutyRecordsRecordIdDelete(
        groupId: _groupId,
        recordId: recordId,
      );
    }
    final rules = (await client.apiV1GroupsGroupIdDaydutyRulesGet(
      groupId: _groupId,
    )).body?.items;
    for (final rule in rules ?? const <DaydutyRule>[]) {
      await client.apiV1GroupsGroupIdDaydutyRulesRuleIdDelete(
        groupId: _groupId,
        ruleId: rule.id,
      );
    }
  }

  /// SnackBar の「取り消す」を押す。シートはブラウザの履歴を戻してから閉じるので、知らせが出てもしばらく上に残る。
  /// そのあいだに押すと、シートの外を押したことになる
  Future<void> pressUndo(WidgetTester tester) async {
    final undo = find.widgetWithText(SnackBarAction, '取り消す').hitTestable();
    await pumpUntilFound(tester, undo);
    await tester.tap(undo);
  }

  /// 日直の画面を開き、明日のシートを開く。seed の生徒は1人なので、毎日同じ人が務め、2つ目の帯が明日
  Future<void> openTomorrow(WidgetTester tester) async {
    await pumpApp(tester);
    container.read(routerProvider).go('/groups/$_groupId/console/day_duty');
    final student = find.text(_student);
    await pumpUntilFound(tester, student);
    await tester.tap(student.at(1));
  }

  e2eTest('日直の画面で、明日の日直を今回だけスキップして取り消せる', (tester) async {
    addTearDown(clearDayduty);
    await openTomorrow(tester);
    final skip = find.text('$_studentを今回だけスキップする');
    await pumpUntilFound(tester, skip);
    await tester.tap(skip);

    // スキップしてもほかにいないので、同じ人が務め、帯の2行目にスキップが出る
    final changed = find.text('$_studentをスキップ');
    await pumpUntilFound(tester, changed);
    await pressUndo(tester);

    await pumpUntilGone(tester, changed);
  });

  e2eTest('日直の画面で、明日を日直をしない日に設定して取り消せる', (tester) async {
    addTearDown(clearDayduty);
    await openTomorrow(tester);
    final set = find.text('$_studentの日直をしない日に設定する');
    await pumpUntilFound(tester, set);
    await tester.tap(set);

    // ほかにいないので、誰も務めない
    final nobody = find.text('日直なし');
    await pumpUntilFound(tester, nobody);
    await pressUndo(tester);

    await pumpUntilGone(tester, nobody);
  });

  e2eTest('日直の画面で、日直のない日の明日に日直を追加して取り消せる', (tester) async {
    addTearDown(clearDayduty);
    final client = await container.read(apiClientProvider.future);
    final date = tomorrow();
    final rule = await client.apiV1GroupsGroupIdDaydutyRulesPost(
      groupId: _groupId,
      body: DaydutyRuleInput(
        start: DaydutyRuleInput$Start(date: date),
        end: DaydutyRuleInput$End(
          date: DateTime(date.year, date.month, date.day + 1),
        ),
      ),
    );
    expect(rule.statusCode, 201);
    await pumpApp(tester);
    container.read(routerProvider).go('/groups/$_groupId/console/day_duty');

    final nobody = find.text('日直なし');
    await pumpUntilFound(tester, nobody);
    await tester.tap(nobody);
    final add = find.text('この日に日直を追加する');
    await pumpUntilFound(tester, add);
    await tester.tap(add);

    final added = find.text('日直を追加');
    await pumpUntilFound(tester, added);
    await pressUndo(tester);

    await pumpUntilFound(tester, nobody);
  });

  e2eTest('日直の画面で、明日の日直をほかの日の人と入れ替えて取り消せる', (tester) async {
    // 入れ替えるには2人いるので、1人足して試し、最後に消す
    final partner = 'E2E 入れ替え ${DateTime.now().millisecondsSinceEpoch}';
    final client = await container.read(apiClientProvider.future);
    addTearDown(() async {
      await clearDayduty();
      final members = (await client.apiV1GroupsGroupIdMembersGet(
        groupId: _groupId,
      )).body!.items;
      await client.apiV1GroupsGroupIdMembersDeletePost(
        groupId: _groupId,
        body: MembersDeleteJson(
          ids: [
            for (final m in members)
              if (m.name == partner) m.id,
          ],
        ),
      );
    });
    final created = await client.apiV1GroupsGroupIdMembersPost(
      groupId: _groupId,
      body: MembersCreateJson(names: [partner]),
    );
    expect(created.statusCode, 201);
    final date = tomorrow();
    final day = DateFormat('yyyy-MM-dd').format(date);
    final name = (await client.apiV1GroupsGroupIdDaydutyDaysGet(
      groupId: _groupId,
      from: day,
      to: day,
    )).body!.days.single.members.single.name;
    final other = name == partner ? _student : partner;
    await pumpApp(tester);
    container.read(routerProvider).go('/groups/$_groupId/console/day_duty');

    // 2人が交互に務めるので、明日の人の最初の帯が明日
    final band = find.text(name);
    await pumpUntilFound(tester, band);
    await tester.tap(band.first);
    final open = find.text('$nameをほかの日の人と入れ替える').hitTestable();
    await pumpUntilFound(tester, open);
    await tester.tap(open);
    final candidate = find
        .descendant(
          of: find.byType(RadioGroup<DateTime>),
          matching: find.text(other),
        )
        .hitTestable();
    await pumpUntilFound(tester, candidate);
    await tester.tap(candidate.first);
    await tester.pump();
    await tester.tap(find.widgetWithText(TextButton, '入れ替える'));

    final swapped = find.textContaining('の順番を入れ替え');
    await pumpUntilGone(tester, find.byType(RadioGroup<DateTime>));
    await pumpUntilFound(tester, swapped);
    await pressUndo(tester);

    await pumpUntilGone(tester, swapped);
  });

  e2eTest('日直のない日を追加し、使わないようにして、削除できる', (tester) async {
    addTearDown(() async {
      // 途中で落ちても、加えた決まりを残さない
      final client = await container.read(apiClientProvider.future);
      final rules = (await client.apiV1GroupsGroupIdDaydutyRulesGet(
        groupId: _groupId,
      )).body?.items;
      for (final rule in rules ?? const <DaydutyRule>[]) {
        await client.apiV1GroupsGroupIdDaydutyRulesRuleIdDelete(
          groupId: _groupId,
          ruleId: rule.id,
        );
      }
    });
    await pumpApp(tester);
    container
        .read(routerProvider)
        .go('/groups/$_groupId/console/day_duty/no_duty_days/new');

    final name = find.widgetWithText(TextField, '名前（任意）');
    await pumpUntilFound(tester, name);
    registerTextInput(tester);
    await tester.enterText(name, 'E2E の休み');
    // 選択肢の文は今日の日付で変わる
    await tester.tap(find.widgetWithText(TextField, '繰り返し'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(MenuItemButton, 'カスタム').last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextField, '週間'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(MenuItemButton, 'か月').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));

    // 名前は追加の画面の欄にもあり、一覧は閉じていく追加の画面の下に先に見えるので、追加の画面が消えてから押す
    await pumpUntilGone(tester, find.text('保存'));
    final saved = find.text('E2E の休み');
    await pumpUntilFound(tester, saved);

    // スイッチは押した向きを先に見せるので、保存できたかは backend に聞く
    await tester.tap(find.byType(Switch));
    final client = await container.read(apiClientProvider.future);
    var enabled = true;
    for (var i = 0; enabled && i < 50; i++) {
      await tester.pump(const Duration(milliseconds: 200));
      final rules = await client.apiV1GroupsGroupIdDaydutyRulesGet(
        groupId: _groupId,
      );
      enabled = rules.body!.items.single.enabled;
    }
    expect(enabled, isFalse);

    await tester.tap(saved);
    final delete = find.byWidgetPredicate(
      (w) => w is OutlinedButton && w.enabled,
    );
    await pumpUntilFound(tester, delete);
    await tester.tap(delete);
    await pumpUntilFound(tester, find.text('削除する'));
    await tester.tap(find.text('削除する'));

    await pumpUntilFound(tester, find.text('まだありません。'));
  });

  e2eTest('生徒ごとの除外日を追加して削除できる', (tester) async {
    addTearDown(() async {
      // 途中で落ちても、加えた除外日を残さない
      final client = await container.read(apiClientProvider.future);
      final rules = (await client.apiV1GroupsGroupIdDaydutyRulesGet(
        groupId: _groupId,
      )).body?.items;
      for (final rule in rules ?? const <DaydutyRule>[]) {
        await client.apiV1GroupsGroupIdDaydutyRulesRuleIdDelete(
          groupId: _groupId,
          ruleId: rule.id,
        );
      }
    });
    await pumpApp(tester);
    container
        .read(routerProvider)
        .go('/groups/$_groupId/console/day_duty/exclusions/new');

    // 欄は読み込み中も出ているので、押せるようになるのを待つ
    final student = find.byWidgetPredicate(
      (w) => w is DropdownMenu<String> && w.enabled,
    );
    await pumpUntilFound(tester, student);
    await tester.tap(student);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(MenuItemButton, _student).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));

    // 一覧は閉じていく追加の画面の下に先に見えるので、追加の画面が消えてから押す
    await pumpUntilGone(tester, find.text('保存'));
    final saved = find.text(_student);
    await pumpUntilFound(tester, saved);
    await tester.tap(saved);
    await pumpUntilFound(tester, find.text('削除'));
    await tester.tap(find.text('削除'));
    await pumpUntilFound(tester, find.text('削除する'));
    await tester.tap(find.text('削除する'));

    await pumpUntilFound(tester, find.text('まだありません。'));
  });

  // 送る JSON の形は生成コードが作るので、本物の backend の検証まで通して確かめる
  e2eTest('コンソールでグループ名を保存できる', (tester) async {
    await pumpApp(tester);
    container.read(routerProvider).go('/groups/$_groupId/console');

    // 読み込むまで欄は入力できない。前の実行で名前が変わっていてもよいよう、
    // 種から入れた名前ではなく、入力できるようになるのを待つ
    await pumpUntilFound(
      tester,
      find.byWidgetPredicate((w) => w is TextField && w.enabled == true),
    );
    registerTextInput(tester);
    await tester.enterText(
      find.byType(TextField),
      'E2E ${DateTime.now().millisecondsSinceEpoch}',
    );
    await tester.pump();
    await tester.tap(find.text('保存'));

    await pumpUntilFound(tester, find.text('グループ名を保存しました。'));
  });

  // seed のイベントのカレンダーはトップと教室画面のテストが読むので、変えたら元に戻す
  e2eTest('コンソールでイベントのカレンダーを保存できる', (tester) async {
    final calendarId = 'e2e-${DateTime.now().millisecondsSinceEpoch}';
    final client = await container.read(apiClientProvider.future);
    final original = (await client.apiV1GroupsGroupIdCalendarsGet(
      groupId: _groupId,
    )).body!.events.calendarId;
    addTearDown(() async {
      final restored = await client.apiV1GroupsGroupIdCalendarsKindPut(
        groupId: _groupId,
        kind: ApiV1GroupsGroupIdCalendarsKindPutKind.events,
        body: GroupCalendarPutJson(calendarId: original),
      );
      // 戻せないと、イベントを読むほかのテストが理由の分からないまま落ちる
      expect(restored.isSuccessful, isTrue);
    });
    await pumpApp(tester);
    // 欄は開くとすぐにフォーカスを取るので、そのときの入力の接続が差し替え先に向くよう先に登録する
    registerTextInput(tester);
    container.read(routerProvider).go('/groups/$_groupId/console/calendar');

    final change = find.widgetWithText(TextButton, '変更する');
    await pumpUntilFound(
      tester,
      find.byWidgetPredicate((w) => w is TextButton && w.onPressed != null),
    );
    await tester.tap(change.last);
    await pumpUntilFound(
      tester,
      find.byWidgetPredicate((w) => w is TextField && w.enabled == true),
    );
    await tester.enterText(find.byType(TextField), calendarId);
    await tester.pump();
    await tester.tap(find.text('保存'));

    // 保存できると一覧へ戻り、保存した ID が出る
    await pumpUntilFound(tester, find.text(calendarId));
    expect(
      container.read(routerProvider).routeInformationProvider.value.uri.path,
      '/groups/$_groupId/console/calendar',
    );
  });

  // seed の地点は教室画面の天気が読むので、変えたら元に戻す
  e2eTest('コンソールで天気の地点を市区町村から選んで保存できる', (tester) async {
    final client = await container.read(apiClientProvider.future);
    final original = (await client.apiV1GroupsIdGet(id: _groupId))
        .body!
        .weatherPoint
        .municipality
        .code;
    addTearDown(() async {
      final restored = await client.apiV1GroupsIdPatch(
        id: _groupId,
        body: GroupPatchJson(weatherMunicipalityCode: original),
      );
      expect(restored.isSuccessful, isTrue);
    });
    await pumpApp(tester);
    registerTextInput(tester);
    container.read(routerProvider).go('/groups/$_groupId/console/weather');

    final municipality = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.labelText == '市区町村',
    );
    await pumpUntilFound(
      tester,
      find.byWidgetPredicate(
        (w) =>
            w is TextField &&
            w.decoration?.labelText == '市区町村' &&
            w.enabled == true,
      ),
    );
    await tester.tap(municipality);
    await tester.pump();
    await tester.enterText(municipality, '府中');
    // seed の地点の東京都で絞られているので、都道府県は添えずに出る
    final fuchu = find.widgetWithText(MenuItemButton, '府中市');
    await pumpUntilFound(tester, fuchu);
    await tester.tap(fuchu);
    // MenuItemButton は押した次のフレームで onPressed を呼ぶ。候補が閉じるまでは保存の上に重なっている
    await pumpUntilGone(tester, fuchu);
    await tester.tap(find.text('保存'));

    await pumpUntilFound(tester, find.text('天気の地点を保存しました。'));
    final saved = (await client.apiV1GroupsIdGet(id: _groupId))
        .body!
        .weatherPoint
        .municipality;
    expect(saved.code, '132063');
  });

  // 登録の解除はしない。解除すると Slack の設定がすべて消え、ほかのテストが読む連携がなくなる。
  // 同じワークスペースのトークンへの変更だけを通す。偽の Slack はどのトークンも受け付ける
  e2eTest('Slack 連携の画面で、貼ったトークンを確かめて登録する', (tester) async {
    await pumpApp(tester);
    registerTextInput(tester);
    container.read(routerProvider).go('/groups/$_groupId/console/slack');

    await pumpUntilFound(tester, find.text('E2E 小学校'));
    await tester.tap(find.text('トークンを変更'));
    await pumpUntilFound(tester, find.text('ボットトークンを変更'));
    await tester.enterText(
      find.widgetWithText(TextField, 'ボットトークン'),
      'xoxb-e2e-registered',
    );

    // 貼ったトークンを確かめ終えると保存できる
    final save = find.byWidgetPredicate(
      (w) => w is FilledButton && w.onPressed != null,
    );
    await pumpUntilFound(tester, save);
    await tester.tap(save);

    // 登録すると Slack 連携の画面へ戻り、ワークスペースが出る
    await pumpUntilGone(tester, find.text('ボットトークンを変更'));
    await pumpUntilFound(tester, find.text('E2E 小学校'));
    expect(
      container.read(routerProvider).routeInformationProvider.value.uri.path,
      '/groups/$_groupId/console/slack',
    );
  });

  e2eTest('Slack 連携の画面で、イベントの通知を切り替え、送り先のチャンネルを選ぶ', (tester) async {
    // ほかのテストや次の実行が読む seed の設定に戻す
    addTearDown(() async {
      final client = await container.read(apiClientProvider.future);
      final restored = await client.apiV1GroupsIdPatch(
        id: _groupId,
        body: const GroupPatchJson(
          slackEventChannelId: 'slack',
          eventNotificationEnabled: true,
        ),
      );
      expect(restored.isSuccessful, isTrue);
    });
    await pumpApp(tester);
    container.read(routerProvider).go('/groups/$_groupId/console/slack');

    await pumpUntilFound(tester, find.text('# e2e-お知らせ'));
    final eventSwitch = find.widgetWithText(SwitchListTile, '当日のイベントを通知する');
    bool switchValue() => tester.widget<SwitchListTile>(eventSwitch).value;
    expect(switchValue(), isTrue);

    // 切ると保存し、グループの設定でも切れている。保存を待つ間も押せるので、画面ではなく設定で確かめる
    final client = await container.read(apiClientProvider.future);
    Future<void> saved(bool value, String description) async {
      final deadline = DateTime.now().add(const Duration(seconds: 30));
      while (DateTime.now().isBefore(deadline)) {
        await tester.pump(const Duration(milliseconds: 200));
        final group = await client.apiV1GroupsIdGet(id: _groupId);
        if (group.body?.eventNotificationEnabled == value) return;
      }
      throw TestFailure('30 秒以内に$descriptionになりませんでした');
    }

    await tester.ensureVisible(eventSwitch);
    await tester.tap(eventSwitch);
    await saved(false, 'イベントの通知を切って保存した状態');
    expect(switchValue(), isFalse);
    await tester.tap(eventSwitch);
    await saved(true, 'イベントの通知を入れて保存した状態');
    await pumpUntil(tester, () => switchValue(), 'イベントの通知が入った表示');

    // 送り先を選ぶと保存して戻り、選んだチャンネルが出る
    final change = find.widgetWithText(TextButton, '変更');
    await pumpUntilFound(
      tester,
      find.byWidgetPredicate(
        (w) =>
            w is TextButton &&
            w.onPressed != null &&
            w.child is Text &&
            (w.child! as Text).data == '変更',
      ),
    );
    await tester.ensureVisible(change);
    await tester.tap(change);
    final channel = find.byWidgetPredicate(
      (w) => w is DropdownMenu<String> && w.enabled,
    );
    await pumpUntilFound(tester, channel);
    await tester.tap(channel);
    await pumpUntilFound(tester, find.text('e2e-行事'));
    await tester.tap(find.text('e2e-行事').last);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.widgetWithText(FilledButton, '保存'));

    await pumpUntilGone(tester, find.widgetWithText(FilledButton, '保存'));
    await pumpUntilFound(tester, find.text('# e2e-行事'));
    expect(
      container.read(routerProvider).routeInformationProvider.value.uri.path,
      '/groups/$_groupId/console/slack',
    );
  });

  // seed の生徒は教室画面のテストが日直として読むので触らず、作った2人だけを並べ替えて消す
  e2eTest('メンバーの画面で生徒を追加・編集・並べ替え・削除し、Slack アカウントを設定して外せる', (tester) async {
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final first = 'E2E 一 $stamp';
    final renamed = 'E2E 一改 $stamp';
    final second = 'E2E 二 $stamp';
    final slackField = inDialog(find.widgetWithText(TextField, 'Slack アカウント'));
    List<Member> members() =>
        container.read(membersProvider(_groupId)).value ?? const [];
    String idOf(String name) => members().firstWhere((m) => m.name == name).id;

    // 途中で落ちても、作った生徒を在籍のまま残さない。残ると日直に入り、Slack の人も設定済みのままになる
    final created = <String>{};
    addTearDown(() async {
      final client = await container.read(apiClientProvider.future);
      final remaining = (await client.apiV1GroupsGroupIdMembersGet(
        groupId: _groupId,
      )).body!.items.where((m) => created.contains(m.id));
      if (remaining.isEmpty) return;
      await client.apiV1GroupsGroupIdMembersDeletePost(
        groupId: _groupId,
        body: MembersDeleteJson(ids: [for (final m in remaining) m.id]),
      );
    });

    // 保存のあと、一覧と結びつけは別々に読み直す。結びつけを読み終える前に編集を開くと、欄に前の設定が入る
    Future<void> waitForSlackLink(String memberId, String? slackUserId) =>
        pumpUntil(tester, () {
          final links = container.read(slackLinksProvider(_groupId));
          return !links.isLoading &&
              links.value
                      ?.where((l) => l.memberId == memberId)
                      .firstOrNull
                      ?.slackUserId ==
                  slackUserId;
        }, '$memberId の Slack アカウントが $slackUserId');

    Future<void> openEditDialog(String name) async {
      await tester.tap(
        find.descendant(
          of: find.byKey(ValueKey(idOf(name))),
          matching: find.byTooltip('編集'),
        ),
      );
      await pumpUntilFound(tester, slackField);
    }

    await pumpApp(tester);
    container.read(routerProvider).go('/groups/$_groupId/console/member');
    await pumpUntilFound(tester, find.text(_student));
    registerTextInput(tester);

    Future<void> add(String name, {String? slack}) async {
      // 先生の区画にも「追加」がある。生徒の区画が上にある
      await tester.tap(find.widgetWithText(FilledButton, '追加').first);
      await pumpUntilFound(tester, slackField);
      await tester.enterText(
        inDialog(find.widgetWithText(TextField, '名前')),
        name,
      );
      if (slack != null) await tester.enterText(slackField, slack);
      await tester.pump();
      await tester.tap(inDialog(find.widgetWithText(TextButton, '追加')));
      await pumpUntilGone(tester, find.byType(AlertDialog));
      await pumpUntilFound(tester, find.text(name));
      created.add(idOf(name));
    }

    await add(first, slack: _slackHandle);
    await add(second);

    await waitForSlackLink(idOf(first), _slackUserId);
    await openEditDialog(first);
    expect(
      find.descendant(of: slackField, matching: find.text(_slackHandle)),
      findsOneWidget,
    );
    await tester.enterText(
      inDialog(find.widgetWithText(TextField, '名前')),
      renamed,
    );
    await tester.tap(
      find.descendant(of: slackField, matching: find.byTooltip('消す')),
    );
    await tester.pump();
    await tester.tap(inDialog(find.widgetWithText(TextButton, '保存')));
    await pumpUntilGone(tester, find.byType(AlertDialog));
    await pumpUntilFound(tester, find.text(renamed));

    await waitForSlackLink(idOf(renamed), null);
    await openEditDialog(renamed);
    expect(
      find.descendant(of: slackField, matching: find.text(_slackHandle)),
      findsNothing,
    );
    await tester.tap(inDialog(find.widgetWithText(TextButton, 'キャンセル')));
    await pumpUntilGone(tester, find.byType(AlertDialog));

    // 末尾へ動かす。遠くまでドラッグしても行は一覧の枠に留まり、末尾に入る
    final gesture = await tester.startGesture(
      tester.getCenter(
        find.descendant(
          of: find.byKey(ValueKey(idOf(renamed))),
          matching: find.byIcon(Symbols.drag_indicator),
        ),
      ),
    );
    await gesture.moveBy(const Offset(0, 20));
    await tester.pump();
    await gesture.moveBy(const Offset(0, 2000));
    await tester.pump();
    await gesture.up();
    // 保存し終えると一覧を読み直すので、読み直した並びで確かめる
    List<String> names() => [for (final m in members()) m.name];
    await pumpUntil(
      tester,
      () =>
          names().contains(second) &&
          names().indexOf(second) < names().indexOf(renamed),
      '$second が $renamed より前',
    );

    await tester.tap(find.widgetWithText(OutlinedButton, '削除').first);
    await tester.pump();
    await tester.tap(find.text(renamed));
    await tester.tap(find.text(second));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '削除'));
    await pumpUntilFound(tester, find.text('2人を削除しますか？'));
    await tester.tap(inDialog(find.widgetWithText(TextButton, '削除')));
    await pumpUntilGone(tester, find.byType(AlertDialog));
    await pumpUntilGone(tester, find.text(renamed));
    await pumpUntilGone(tester, find.text(second));
  });

  e2eTest('メンバーの画面で先生を追加・編集・削除できる', (tester) async {
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final name = 'E2E 先生 $stamp';
    final renamed = 'E2E 先生改 $stamp';
    final nameField = inDialog(find.widgetWithText(TextField, '名前'));

    // 途中で落ちても、作った先生を残さない
    addTearDown(() async {
      final client = await container.read(apiClientProvider.future);
      final remaining = (await client.apiV1GroupsGroupIdTeachersGet(
        groupId: _groupId,
      )).body!.items.where((t) => t.name == name || t.name == renamed);
      if (remaining.isEmpty) return;
      await client.apiV1GroupsGroupIdTeachersDeletePost(
        groupId: _groupId,
        body: TeachersDeleteJson(ids: [for (final t in remaining) t.id]),
      );
    });

    await pumpApp(tester);
    container.read(routerProvider).go('/groups/$_groupId/console/member');
    await pumpUntilFound(tester, find.text(_student));
    registerTextInput(tester);

    // 生徒の区画にも「追加」と「削除」がある。先生の区画が下にある
    await tester.tap(find.widgetWithText(FilledButton, '追加').last);
    await pumpUntilFound(tester, find.text('先生を追加'));
    await tester.enterText(nameField, name);
    await tester.pump();
    await tester.tap(inDialog(find.widgetWithText(TextButton, '追加')));
    await pumpUntilGone(tester, find.byType(AlertDialog));
    await pumpUntilFound(tester, find.text(name));

    // 先生の行にはキーが無いので、名前に最も近い InkWell (行) からたどる
    await tester.tap(
      find.descendant(
        of: find
            .ancestor(of: find.text(name), matching: find.byType(InkWell))
            .first,
        matching: find.byTooltip('編集'),
      ),
    );
    await pumpUntilFound(tester, find.text('先生を編集'));
    await tester.enterText(nameField, renamed);
    await tester.pump();
    await tester.tap(inDialog(find.widgetWithText(TextButton, '保存')));
    await pumpUntilGone(tester, find.byType(AlertDialog));
    await pumpUntilFound(tester, find.text(renamed));

    await tester.tap(find.widgetWithText(OutlinedButton, '削除').last);
    await tester.pump();
    await tester.tap(find.text(renamed));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '削除'));
    await pumpUntilFound(tester, find.text('1人を削除しますか？'));
    await tester.tap(inDialog(find.widgetWithText(TextButton, '削除')));
    await pumpUntilGone(tester, find.byType(AlertDialog));
    await pumpUntilGone(tester, find.text(renamed));
  });

  e2eTest('教室ディスプレイをコードと QR コードの画面で登録し、名前を変えて登録を解除できる', (tester) async {
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final byCode = 'E2E コード $stamp';
    final byQr = 'E2E QR $stamp';
    final renamed = 'E2E 改 $stamp';
    final names = {byCode, byQr, renamed};

    // 途中で落ちても、作った端末を残さない
    addTearDown(() async {
      final client = await container.read(apiClientProvider.future);
      final displays = (await client.apiV1GroupsGroupIdDisplaysGet(
        groupId: _groupId,
      )).body!.items.where((d) => names.contains(d.name));
      for (final display in displays) {
        await client.apiV1GroupsGroupIdDisplaysDisplayIdDelete(
          groupId: _groupId,
          displayId: display.id,
        );
      }
    });

    Finder actionOf(String name, String tooltip) => find.descendant(
      of: find.widgetWithText(ListTile, name),
      matching: find.byTooltip(tooltip),
    );

    Future<void> remove(String name) async {
      await tester.tap(actionOf(name, '登録を解除'));
      await pumpUntilFound(tester, find.text('「$name」の登録を解除しますか？'));
      await tester.tap(inDialog(find.text('登録を解除')));
      await pumpUntilGone(tester, find.byType(AlertDialog));
      await pumpUntilGone(tester, find.text(name));
    }

    await pumpApp(tester);
    registerTextInput(tester);

    // 管理者がコンソールでコードを打つ
    container.read(routerProvider).go('/groups/$_groupId/console/displays');
    await pumpUntilFound(tester, find.text('ディスプレイを登録'));
    await tester.tap(find.text('ディスプレイを登録'));
    await pumpUntilFound(tester, find.byType(CodeField));
    await tester.enterText(
      find.descendant(
        of: find.byType(CodeField),
        matching: find.byType(TextField),
      ),
      await issuePairingCode(),
    );
    await tester.enterText(find.widgetWithText(TextField, '名前（任意）'), byCode);
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '登録'));
    await pumpUntilGone(tester, find.byType(CodeField));
    await pumpUntilFound(tester, find.text(byCode));

    await tester.tap(actionOf(byCode, '名前を変更'));
    await pumpUntilFound(
      tester,
      inDialog(find.widgetWithText(TextField, '名前')),
    );
    await tester.enterText(
      inDialog(find.widgetWithText(TextField, '名前')),
      renamed,
    );
    await tester.pump();
    await tester.tap(inDialog(find.widgetWithText(TextButton, '保存')));
    await pumpUntilGone(tester, find.byType(AlertDialog));
    await pumpUntilFound(tester, find.text(renamed));
    await remove(renamed);

    // 管理者がディスプレイの QR コードを読み取って開く画面。登録するとコンソールの一覧に戻る
    container
        .read(routerProvider)
        .go(
          Uri(
            path: '/display/register',
            queryParameters: {'code': await issuePairingCode()},
          ).toString(),
        );
    await pumpUntilFound(tester, find.text('教室ディスプレイを登録'));
    await tester.enterText(find.widgetWithText(TextField, '名前（任意）'), byQr);
    // 参加しているグループを読み終えると、最初のグループが選ばれて押せるようになる
    final register = find.widgetWithText(FilledButton, '登録');
    await pumpUntil(
      tester,
      () => tester.widget<FilledButton>(register).onPressed != null,
      '「登録」が押せる状態',
    );
    await tester.tap(register);
    // 登録の画面の名前の欄にも同じ文字があるので、一覧に戻るのを待ってから探す
    await pumpUntilGone(tester, find.text('教室ディスプレイを登録'));
    await pumpUntilFound(tester, find.widgetWithText(ListTile, byQr));
    await remove(byQr);
  });

  e2eTest('個人の設定で別の Google アカウントと連携できる', (tester) async {
    // 差し替えは最近ログインしていないと、ログインし直すダイアログに進む。ほかのテストの間に時間がたっている
    await signIn();
    // 次の実行でも、連携していない状態から差し替える
    addTearDown(() async {
      try {
        await FirebaseAuth.instance.currentUser?.unlink('google.com');
      } on FirebaseException catch (_) {
        // 連携する前に落ちたときは外すものがない
      }
    });
    await pumpApp(tester);
    container.read(routerProvider).go('/groups/$_groupId/settings');

    final link = find.widgetWithText(TextButton, '別アカウントと連携する');
    await pumpUntilFound(tester, link);
    await pumpUntil(
      tester,
      () => tester.widget<TextButton>(link).onPressed != null,
      '「別アカウントと連携する」が押せる状態',
    );
    // ログインした時刻を読み終える前に押すと、ログインし直すダイアログに進む
    await pumpUntil(
      tester,
      () => loggedInRecently(container.read(authTimeProvider).value),
      'ログインした時刻を読み終えた状態',
    );
    await tester.tap(link);

    await pumpUntilFound(tester, find.text('Google の連携を変更しました。'));
    await pumpUntilFound(tester, find.text(_googleEmail));
  });
}
