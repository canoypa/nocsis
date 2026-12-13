import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';

import 'exclusions_test.dart' show answerRules, rules;
import 'test_app.dart';

const noDutyDays = '$location/no_duty_days';

/// 土日と冬休み。生徒ごとの除外日 [rules] も混ぜて返す
final noDutyRules = [
  const DaydutyRule(id: 'n1', recurrence: 'RRULE:FREQ=WEEKLY;BYDAY=SA,SU'),
  DaydutyRule(
    id: 'n2',
    summary: '冬休み',
    start: DaydutyRule$Start(date: DateTime(2026, 12, 24)),
    end: DaydutyRule$End(date: DateTime(2027, 1, 8)),
  ),
];

void main() {
  late DaydutyTestApp app;

  setUpAll(() {
    registerFallbackValue(const DaydutyRuleInput());
  });
  setUp(() {
    app = DaydutyTestApp();
    answerRules(app, [...noDutyRules, ...rules]);
  });
  tearDown(() => app.dispose());

  testWidgets('日直の画面の設定から、日直のない日だけの一覧を開ける', (tester) async {
    await app.pump(tester);

    await tester.tap(find.text('日直のない日'));
    await tester.pumpAndSettle();

    expect(app.currentLocation, noDutyDays);
    expect(find.text('毎週 土曜日、日曜日'), findsOneWidget);
    expect(find.text('冬休み'), findsOneWidget);
    expect(find.text('2026年12月24日 – 2027年1月7日'), findsOneWidget);
    expect(find.text('テスト 三郎'), findsNothing);
  });

  testWidgets('名前と曜日を入れて追加すると、生徒を指さずに送る', (tester) async {
    when(
      () => app.mockApi.apiV1GroupsGroupIdDaydutyRulesPost(
        groupId: 'g1',
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async => response(201, noDutyRules.first));
    await app.pump(tester, path: noDutyDays);
    await tester.tap(find.text('追加'));
    await tester.pumpAndSettle();

    expect(find.text('日直のない日を追加'), findsOneWidget);
    expect(find.byType(DropdownMenu<String>), findsNothing);
    await tester.enterText(
      find.widgetWithText(TextField, '名前 (任意)'),
      ' 学校の休み ',
    );
    await tester.tap(find.widgetWithText(FilterChip, '土'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilterChip, '日'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    final sent =
        verify(
              () => app.mockApi.apiV1GroupsGroupIdDaydutyRulesPost(
                groupId: 'g1',
                body: captureAny(named: 'body'),
              ),
            ).captured.single
            as DaydutyRuleInput;
    expect(sent.toJson(), {
      'summary': '学校の休み',
      'recurrence': 'RRULE:FREQ=WEEKLY;BYDAY=SA,SU',
    });
    expect(app.currentLocation, noDutyDays);
  });

  testWidgets('名前を空にして保存すると、名前を外す', (tester) async {
    when(
      () => app.mockApi.apiV1GroupsGroupIdDaydutyRulesRuleIdPut(
        groupId: 'g1',
        ruleId: 'n2',
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async => response(200, noDutyRules.last));
    await app.pump(tester, path: '$noDutyDays/n2/edit');

    await tester.enterText(find.widgetWithText(TextField, '名前 (任意)'), '');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    final sent =
        verify(
              () => app.mockApi.apiV1GroupsGroupIdDaydutyRulesRuleIdPut(
                groupId: 'g1',
                ruleId: 'n2',
                body: captureAny(named: 'body'),
              ),
            ).captured.single
            as DaydutyRuleInput;
    expect(sent.toJson(), {
      'start': {'date': '2026-12-24'},
      'end': {'date': '2027-01-08'},
    });
  });

  testWidgets('削除の確認では、名前で指す', (tester) async {
    await app.pump(tester, path: '$noDutyDays/n2/edit');

    await tester.tap(find.text('削除'));
    await tester.pumpAndSettle();

    expect(find.text('日直のない日を削除'), findsOneWidget);
    expect(find.text('「冬休み」を削除します。'), findsOneWidget);
  });

  testWidgets('生徒ごとの除外日を、日直のない日の URL では開かない', (tester) async {
    await app.pump(tester, path: '$noDutyDays/r1/edit');

    expect(find.text('保存'), findsNothing);
  });
}
