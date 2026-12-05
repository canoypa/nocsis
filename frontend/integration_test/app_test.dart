import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:nocsis/features/console/members/members_provider.dart';
import 'package:nocsis/firebase_environment.dart';
import 'package:nocsis/main.dart';
import 'package:nocsis/routes/router.dart';

// backend/scripts/seed.ts がエミュレータに作るデータと、backend/e2e/fake_external_apis.ts が
// 返す偽の予定。
const _email = 'member@example.com';
const _password = 'e2e-password';
const _groupId = 'test_group';
const _student = 'テスト 太郎';
const _className = 'E2E 国語';
const _eventName = 'E2E 遠足';
const _slackHandle = '@E2E 一郎';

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

Finder inDialog(Finder finder) =>
    find.descendant(of: find.byType(AlertDialog), matching: finder);

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await Firebase.initializeApp(options: firebaseOptions);
    await FirebaseAuth.instance.useAuthEmulator('localhost', 9099);
    await initializeDateFormatting('ja_JP');
    // ログイン画面は Google のポップアップしか持たず、ブラウザ自動操作では通せない。
    try {
      await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: _email,
        password: _password,
      );
    } on FirebaseException catch (e) {
      // profile ビルドは例外の型名が minify され、そのまま投げると原因が読めない。
      throw TestFailure('ログインに失敗しました: ${e.code} ${e.message}');
    }
  });

  late ProviderContainer container;

  setUp(() {
    container = ProviderContainer();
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

  /// 今の一覧で、名前が [name] の生徒の ID
  String memberIdOf(String name) => container
      .read(membersProvider(_groupId))
      .requireValue
      .firstWhere((m) => m.name == name)
      .id;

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

  // 前の実行で残った生徒がいても通るよう、名前は毎回変え、並びは作った2人の前後だけを見る。
  // seed の生徒は教室画面のテストが日直として読むので触らない
  e2eTest('メンバーの画面で生徒を追加・編集・並べ替え・削除し、Slack アカウントを設定して外せる', (tester) async {
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final first = 'E2E 一 $stamp';
    final renamed = 'E2E 一改 $stamp';
    final second = 'E2E 二 $stamp';
    final slackField = inDialog(find.widgetWithText(TextField, 'Slack アカウント'));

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
    }

    await add(first, slack: _slackHandle);
    await add(second);

    // 開いたときの欄は保存した結びつけから入るので、追加で設定できたかが分かる
    await tester.tap(
      find.descendant(
        of: find.byKey(ValueKey(memberIdOf(first))),
        matching: find.byTooltip('編集'),
      ),
    );
    await pumpUntilFound(tester, slackField);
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

    await tester.tap(
      find.descendant(
        of: find.byKey(ValueKey(memberIdOf(renamed))),
        matching: find.byTooltip('編集'),
      ),
    );
    await pumpUntilFound(tester, slackField);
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
          of: find.byKey(ValueKey(memberIdOf(renamed))),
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
    final deadline = DateTime.now().add(const Duration(seconds: 30));
    List<String> names() => [
      for (final m in container.read(membersProvider(_groupId)).value ?? [])
        m.name,
    ];
    while (!(names().indexOf(second) < names().indexOf(renamed))) {
      if (DateTime.now().isAfter(deadline)) {
        throw TestFailure('並べ替えが保存されませんでした: ${names()}');
      }
      await tester.pump(const Duration(milliseconds: 200));
    }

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
}
