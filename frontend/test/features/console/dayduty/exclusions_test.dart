import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocsis/components/problem_notice.dart';
import 'package:nocsis/features/console/dayduty/rules/rule_schedule.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';

import 'test_app.dart';

const exclusions = '$location/exclusions';

/// テスト 三郎 は毎週水曜日、テスト 五郎 は 12/21 から 12/25 まで
final rules = [
  const DaydutyRule(
    id: 'r1',
    member: DaydutyRule$Member(id: 's2', name: 'テスト 三郎'),
    recurrence: 'RRULE:FREQ=WEEKLY;BYDAY=WE',
  ),
  DaydutyRule(
    id: 'r2',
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
    expect(find.text('毎週 水曜日'), findsOneWidget);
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

  testWidgets('生徒と曜日を選ぶまで保存できず、保存すると一覧へ戻る', (tester) async {
    when(
      () => app.mockApi.apiV1GroupsGroupIdDaydutyRulesPost(
        groupId: 'g1',
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async => response(201, rules.first));
    await app.pump(tester, path: exclusions);
    await tester.tap(find.text('追加'));
    await tester.pumpAndSettle();
    expect(app.currentLocation, '$exclusions/new');

    FilledButton save() =>
        tester.widget(find.widgetWithText(FilledButton, '保存'));
    expect(save().onPressed, isNull);

    await tester.tap(find.byType(DropdownMenu<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('テスト 二郎').last);
    await tester.pumpAndSettle();
    expect(save().onPressed, isNull);

    await tester.tap(find.widgetWithText(FilterChip, '金'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(sentBody().toJson(), {
      'member': 's1',
      'recurrence': 'RRULE:FREQ=WEEKLY;BYDAY=FR',
    });
    expect(app.currentLocation, exclusions);
  });

  testWidgets('繰り返さないなら、開始日を選ぶと終了日も同じ日になる', (tester) async {
    when(
      () => app.mockApi.apiV1GroupsGroupIdDaydutyRulesPost(
        groupId: 'g1',
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async => response(201, rules.last));
    await app.pump(tester, path: '$exclusions/new');
    await tester.tap(find.byType(DropdownMenu<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('テスト 五郎').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownMenu<RuleRepeat>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('繰り返さない').last);
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(TextField, '開始日'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('22'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    expect(find.text('2026/12/22'), findsNWidgets(2));
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(sentBody().toJson(), {
      'member': 's4',
      'start': {'date': '2026-12-22'},
      'end': {'date': '2026-12-23'},
    });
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

    expect(find.text('日直をしない日を変更'), findsOneWidget);
    expect(
      tester.widget<FilterChip>(find.widgetWithText(FilterChip, '水')).selected,
      isTrue,
    );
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
    expect(find.text('テスト 三郎の日直をしない日「毎週 水曜日」を削除します。'), findsOneWidget);
    await tester.tap(find.text('削除する'));
    await tester.pumpAndSettle();

    expect(app.currentLocation, exclusions);
    expect(find.text('テスト 三郎'), findsNothing);
    expect(find.text('テスト 五郎'), findsOneWidget);
  });

  testWidgets('選んだ後に生徒の名前を打ち換えたら、選び直すまで保存できない', (tester) async {
    await app.pump(tester, path: '$exclusions/r1/edit');
    FilledButton save() =>
        tester.widget(find.widgetWithText(FilledButton, '保存'));
    expect(save().onPressed, isNotNull);

    await tester.enterText(find.byType(DropdownMenu<String>), 'テスト 四');
    await tester.pumpAndSettle();

    expect(save().onPressed, isNull);
  });

  testWidgets('繰り返さないに替えると、終了日を開始日より前に残さない', (tester) async {
    await app.pump(tester, path: '$exclusions/new');
    await tester.tap(find.widgetWithText(TextField, '開始日'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('22'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('この期間に当たる日がありません。'), findsNothing);

    await tester.tap(find.byType(DropdownMenu<RuleRepeat>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('繰り返さない').last);
    await tester.pumpAndSettle();

    expect(find.text('2026/12/22'), findsNWidgets(2));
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
    expect(find.text('なし'), findsNothing);
    expect(find.text('毎週'), findsNothing);

    loaded.complete();
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'テスト 三郎'), findsOneWidget);
    expect(find.widgetWithText(TextField, '毎週'), findsOneWidget);
    expect(
      tester.widget<FilterChip>(find.widgetWithText(FilterChip, '水')).selected,
      isTrue,
    );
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
