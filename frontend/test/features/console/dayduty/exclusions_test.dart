import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocsis/components/problem_notice.dart';
import 'package:nocsis/features/console/dayduty/rules/rule_repeat.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';

import 'test_app.dart';

const exclusions = '$location/exclusions';

/// テスト 三郎 は毎週水曜日、テスト 五郎 は 12/21 から 12/25 まで
final rules = [
  const DaydutyRule(
    id: 'r1',
    enabled: true,
    member: DaydutyRule$Member(id: 's2', name: 'テスト 三郎'),
    recurrence: 'RRULE:FREQ=WEEKLY;BYDAY=WE',
  ),
  DaydutyRule(
    id: 'r2',
    enabled: true,
    member: const DaydutyRule$Member(id: 's4', name: 'テスト 五郎'),
    start: DaydutyRule$Start(date: DateTime(2026, 12, 21)),
    end: DaydutyRule$End(date: DateTime(2026, 12, 26)),
  ),
];

void main() {
  late DaydutyTestApp app;

  setUpAll(() {
    registerFallbackValue(const DaydutyRuleInput(member: ''));
  });
  setUp(() {
    app = DaydutyTestApp();
    answerRules(app, rules);
  });
  tearDown(() => app.dispose());

  DaydutyRuleInput sentBody() =>
      verify(
            () => app.mockApi.apiV1GroupsGroupIdDaydutyRulesPost(
              groupId: 'g1',
              body: captureAny(named: 'body'),
            ),
          ).captured.single
          as DaydutyRuleInput;

  testWidgets('日直の画面の設定から、除外日の一覧を開ける', (tester) async {
    await app.pump(tester);

    await tester.tap(find.text('日直をしない日'));
    await tester.pumpAndSettle();

    expect(app.currentLocation, exclusions);
    expect(find.text('テスト 三郎'), findsOneWidget);
    expect(find.text('毎週水曜日'), findsOneWidget);
    expect(find.text('テスト 五郎'), findsOneWidget);
    expect(find.text('2026年12月21日 – 12月25日'), findsOneWidget);
  });

  testWidgets('除外日がなければ、まだないと出す', (tester) async {
    answerRules(app, []);
    await app.pump(tester, path: exclusions);

    expect(find.text('まだありません。'), findsOneWidget);
  });

  testWidgets('一覧を読めなければ、問題が起きたと出す', (tester) async {
    when(() => app.mockApi.apiV1GroupsGroupIdDaydutyRulesGet(groupId: 'g1'))
        .thenAnswer((_) async => response<DaydutyRules>(500));
    await app.pump(tester, path: exclusions);

    expect(find.text(unexpectedProblemMessage), findsOneWidget);
  });

  void answerSaved() => when(
    () => app.mockApi.apiV1GroupsGroupIdDaydutyRulesPost(
      groupId: 'g1',
      body: any(named: 'body'),
    ),
  ).thenAnswer((_) async => response(201, rules.first));

  testWidgets('生徒を選ばずに保存すると、欄に知らせてフォーカスを移し、選べば保存できる', (tester) async {
    answerSaved();
    await app.pump(tester, path: exclusions);
    await tester.tap(find.text('追加'));
    await tester.pumpAndSettle();
    expect(app.currentLocation, '$exclusions/new');
    final repeatTop = tester.getTopLeft(menuOf('繰り返し'));

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('生徒を選択してください。'), findsOneWidget);
    expect(tester.getTopLeft(menuOf('繰り返し')), repeatTop);
    expect(
      find.descendant(
        of: find.byType(DropdownMenu<String>),
        matching: find.byWidget(focusedEditable(tester)),
      ),
      findsOneWidget,
    );

    await choose(tester, '生徒', 'テスト 二郎');
    expect(find.text('生徒を選択してください。'), findsNothing);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(sentBody().toJson(), {
      'member': 's1',
      'start': {'date': '2026-12-11'},
      'end': {'date': '2026-12-12'},
    });
    expect(app.currentLocation, exclusions);
  });

  testWidgets('開始日を選ぶと、終了日と繰り返しも合わせて変わる', (tester) async {
    answerSaved();
    await app.pump(tester, path: '$exclusions/new');
    await choose(tester, '生徒', 'テスト 五郎');
    await choose(tester, '繰り返し', '毎週金曜日');

    await pickDate(tester, '開始日', '31');
    expect(find.text('2026年12月31日（木）'), findsNWidgets(2));
    expect(find.widgetWithText(TextField, '毎週木曜日'), findsOneWidget);
    await choose(tester, '繰り返し', '毎月最終木曜日');
    await pickDate(tester, '開始日', '17');
    expect(find.widgetWithText(TextField, '毎月第3木曜日'), findsOneWidget);
    await pickDate(tester, '開始日', '31');
    await choose(tester, '繰り返し', '毎月末日');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(sentBody().toJson(), {
      'member': 's4',
      'start': {'date': '2026-12-31'},
      'end': {'date': '2027-01-01'},
      'recurrence': 'RRULE:FREQ=MONTHLY;BYMONTHDAY=-1',
    });
  });

  testWidgets('毎月の日を選んだ後に開始日を変えると、欄の日も変わる', (tester) async {
    await app.pump(tester, path: '$exclusions/new');
    await choose(tester, '繰り返し', '毎月11日');
    await pickDate(tester, '開始日', '18');
    expect(find.widgetWithText(TextField, '毎月18日'), findsOneWidget);

    await choose(tester, '繰り返し', 'カスタム');
    await pickDate(tester, '開始日', '22');
    expect(find.widgetWithText(TextField, '22日'), findsOneWidget);
  });

  testWidgets('カスタムで間隔と曜日と終わりを決めて保存できる', (tester) async {
    answerSaved();
    await app.pump(tester, path: '$exclusions/new');
    await choose(tester, '生徒', 'テスト 二郎');
    expect(find.text('繰り返しの終了日（任意）'), findsNothing);
    await choose(tester, '繰り返し', 'カスタム');
    expect([
      for (final day in weekdayNames) chip(tester, day).selected,
    ], everyElement(isFalse));

    await tester.tap(find.widgetWithText(FilterChip, '金'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilterChip, '火'));
    await tester.enterText(find.widgetWithText(TextField, '繰り返す間隔'), '2');
    await pickDate(tester, '繰り返しの終了日（任意）', '31');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(sentBody().toJson(), {
      'member': 's1',
      'start': {'date': '2026-12-11'},
      'end': {'date': '2026-12-12'},
      'recurrence': 'RRULE:FREQ=WEEKLY;INTERVAL=2;BYDAY=TU,FR;UNTIL=20261231',
    });
  });

  testWidgets('カスタムの単位を変えると、か月だけ日の決め方を選べる', (tester) async {
    answerSaved();
    await app.pump(tester, path: '$exclusions/new');
    await choose(tester, '生徒', 'テスト 二郎');
    await choose(tester, '繰り返し', 'カスタム');
    await tester.enterText(find.widgetWithText(TextField, '繰り返す間隔'), '3');

    await choose(tester, '週間', '年');
    expect(find.byType(FilterChip), findsNothing);
    expect(menuOf('日'), findsNothing);
    await choose(tester, '年', 'か月');
    await choose(tester, '日', '第2金曜日');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(sentBody().recurrence, 'RRULE:FREQ=MONTHLY;INTERVAL=3;BYDAY=2FR');
  });

  testWidgets('曜日を選ばずに保存すると、曜日の下に知らせて送らない', (tester) async {
    await app.pump(tester, path: '$exclusions/new');
    await choose(tester, '生徒', 'テスト 二郎');
    await choose(tester, '繰り返し', 'カスタム');
    final untilTop = tester.getTopLeft(find.text('繰り返しの終了日（任意）'));

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('曜日を選択してください。'), findsOneWidget);
    expect(tester.getTopLeft(find.text('繰り返しの終了日（任意）')), untilTop);
    expect(app.currentLocation, '$exclusions/new');

    await tester.tap(find.widgetWithText(FilterChip, '月'));
    await tester.pumpAndSettle();
    expect(find.text('曜日を選択してください。'), findsNothing);
  });

  testWidgets('曜日が画面の外にあるときに選ばずに保存すると、曜日まで戻る', (tester) async {
    await app.pump(tester, size: const Size(412, 915), path: '$exclusions/new');
    await choose(tester, '生徒', 'テスト 二郎');
    await choose(tester, '繰り返し', 'カスタム');
    // 低い画面で、下まで送ったところ
    tester.view.physicalSize = const Size(412, 260);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('保存'));
    await tester.pumpAndSettle();
    final monday = find.widgetWithText(FilterChip, '月');
    expect(tester.getTopLeft(monday).dy, isNegative);

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(monday).dy, isNonNegative);
  });

  testWidgets('カスタムで選んだ曜日は、開始日を変えても変わらない', (tester) async {
    await app.pump(tester, path: '$exclusions/new');
    await choose(tester, '繰り返し', 'カスタム');
    await tester.tap(find.widgetWithText(FilterChip, '金'));
    await tester.pumpAndSettle();
    await pickDate(tester, '開始日', '17');

    expect(chip(tester, '金').selected, isTrue);
    expect(chip(tester, '木').selected, isFalse);
  });

  testWidgets('間隔を空にして保存すると、欄に知らせて送らない', (tester) async {
    await app.pump(tester, path: '$exclusions/new');
    await choose(tester, '生徒', 'テスト 二郎');
    await choose(tester, '繰り返し', 'カスタム');
    final interval = find.widgetWithText(TextField, '繰り返す間隔');
    await tester.enterText(interval, '0');
    await tester.pumpAndSettle();
    final chipTop = tester.getTopLeft(find.widgetWithText(FilterChip, '月'));
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(find.text('数字を入力してください。'), findsOneWidget);
    expect(tester.getTopLeft(find.widgetWithText(FilterChip, '月')), chipTop);
    expect(app.currentLocation, '$exclusions/new');

    // 欄を押し直さなくても、続けて打てる
    tester.testTextInput.enterText('1');
    await tester.pumpAndSettle();
    expect(find.text('数字を入力してください。'), findsNothing);
    tester.testTextInput.enterText('12');
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, '12'), findsOneWidget);
  });

  testWidgets('開始日を繰り返しの終わりより後にして保存すると、終わりの欄に知らせて送らない', (tester) async {
    await app.pump(tester, path: '$exclusions/new');
    await choose(tester, '生徒', 'テスト 二郎');
    await choose(tester, '繰り返し', '毎週金曜日');
    await pickDate(tester, '繰り返しの終了日（任意）', '18');
    await pickDate(tester, '開始日', '25');
    final saveTop = tester.getTopLeft(find.text('保存'));
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(find.text('2026年12月25日以降にしてください。'), findsOneWidget);
    expect(tester.getTopLeft(find.text('保存')), saveTop);
    expect(app.currentLocation, '$exclusions/new');

    await tester.tap(find.byTooltip('繰り返しの終了日（任意）を消す'));
    await tester.pumpAndSettle();
    expect(find.text('2026年12月25日以降にしてください。'), findsNothing);
  });

  testWidgets('保存できなければ、見出しの直下に知らせて留まる', (tester) async {
    when(
      () => app.mockApi.apiV1GroupsGroupIdDaydutyRulesRuleIdPut(
        groupId: 'g1',
        ruleId: 'r1',
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async => response<DaydutyRule>(500));
    await app.pump(tester, path: '$exclusions/r1/edit');

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(find.byType(ProblemNotice), findsOneWidget);
    expect(app.currentLocation, '$exclusions/r1/edit');
  });

  testWidgets('変更の画面には今の除外日を出し、置き換えて保存する', (tester) async {
    when(
      () => app.mockApi.apiV1GroupsGroupIdDaydutyRulesRuleIdPut(
        groupId: 'g1',
        ruleId: 'r1',
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async => response(200, rules.first));
    await app.pump(tester, path: '$exclusions/r1/edit');

    expect(find.text('日直をしない日の変更'), findsOneWidget);
    // 開始日のない決まりには、最後に当たった日が入る
    expect(find.text('2026年12月9日（水）'), findsNWidgets(2));
    expect(find.widgetWithText(TextField, '毎週水曜日'), findsOneWidget);
    await choose(tester, '繰り返し', 'カスタム');
    await tester.tap(find.widgetWithText(FilterChip, '木'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    final sent =
        verify(
              () => app.mockApi.apiV1GroupsGroupIdDaydutyRulesRuleIdPut(
                groupId: 'g1',
                ruleId: 'r1',
                body: captureAny(named: 'body'),
              ),
            ).captured.single
            as DaydutyRuleInput;
    expect(sent.toJson(), {
      'member': 's2',
      'start': {'date': '2026-12-09'},
      'end': {'date': '2026-12-10'},
      'recurrence': 'RRULE:FREQ=WEEKLY;BYDAY=WE,TH',
    });
    expect(app.currentLocation, exclusions);
  });

  testWidgets('確かめてから削除し、一覧へ戻る', (tester) async {
    when(
      () => app.mockApi.apiV1GroupsGroupIdDaydutyRulesRuleIdDelete(
        groupId: 'g1',
        ruleId: 'r1',
      ),
    ).thenAnswer((_) async {
      answerRules(app, [rules.last]);
      return response<dynamic>(204);
    });
    await app.pump(tester, path: '$exclusions/r1/edit');

    await tester.tap(find.text('削除'));
    await tester.pumpAndSettle();
    expect(find.text('テスト 三郎の日直をしない日「毎週水曜日」を削除します。'), findsOneWidget);
    await tester.tap(find.text('削除する'));
    await tester.pumpAndSettle();

    expect(app.currentLocation, exclusions);
    expect(find.text('テスト 三郎'), findsNothing);
    expect(find.text('テスト 五郎'), findsOneWidget);
  });

  testWidgets('選んだ後に生徒の名前を打ち換えたら、選び直すまで保存しない', (tester) async {
    await app.pump(tester, path: '$exclusions/r1/edit');

    await tester.enterText(find.byType(DropdownMenu<String>), 'テスト 四');
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(find.text('生徒を選択してください。'), findsOneWidget);
    expect(app.currentLocation, '$exclusions/r1/edit');
  });

  testWidgets('変更する除外日が後から読めると、出しておいた欄に値を入れる', (tester) async {
    final loaded = Completer<void>();
    when(() => app.mockApi.apiV1GroupsGroupIdDaydutyRulesGet(groupId: 'g1'))
        .thenAnswer((_) async {
          await loaded.future;
          return response(200, DaydutyRules(items: rules));
        });
    await app.pump(tester, path: '$exclusions/r1/edit');
    expect(find.widgetWithText(TextField, '開始日'), findsOneWidget);
    expect(find.text('繰り返さない'), findsNothing);

    loaded.complete();
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'テスト 三郎'), findsOneWidget);
    expect(find.widgetWithText(TextField, '毎週水曜日'), findsOneWidget);
  });

  testWidgets('除外日が見つからなければ、問題が起きたと出す', (tester) async {
    await app.pump(tester, path: '$exclusions/missing/edit');

    expect(find.text(unexpectedProblemMessage), findsOneWidget);
    expect(find.text('保存'), findsNothing);
  });
}

void answerRules(DaydutyTestApp app, List<DaydutyRule> items) =>
    when(() => app.mockApi.apiV1GroupsGroupIdDaydutyRulesGet(groupId: 'g1'))
        .thenAnswer((_) async => response(200, DaydutyRules(items: items)));

/// [label] の欄。項目名のない欄は、入っている値で探す
Finder menuOf(String label) => find.ancestor(
  of: find.text(label),
  matching: find.byWidgetPredicate((widget) => widget is DropdownMenu),
);

/// [label] の欄のメニューから [option] を選ぶ
Future<void> choose(WidgetTester tester, String label, String option) async {
  await tester.tap(menuOf(label));
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(MenuItemButton, option).last);
  await tester.pumpAndSettle();
}

/// [label] の欄で、開いた月の [day] 日を選ぶ
Future<void> pickDate(WidgetTester tester, String label, String day) async {
  await tester.tap(find.widgetWithText(TextField, label));
  await tester.pumpAndSettle();
  await tester.tap(
    find.descendant(
      of: find.byType(DatePickerDialog),
      matching: find.text(day),
    ),
  );
  await tester.tap(find.text('OK'));
  await tester.pumpAndSettle();
}

FilterChip chip(WidgetTester tester, String label) =>
    tester.widget(find.widgetWithText(FilterChip, label));

EditableText focusedEditable(WidgetTester tester) => tester
    .widgetList<EditableText>(find.byType(EditableText))
    .singleWhere((editable) => editable.focusNode.hasFocus);
