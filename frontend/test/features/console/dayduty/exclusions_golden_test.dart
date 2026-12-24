// 字形の描き方が OS で違い、macOS で撮った画像は CI の ubuntu と合わない
@TestOn('linux')
library;

import 'dart:async';

import 'package:chopper/chopper.dart' as chopper;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';

import '../../../helpers/app_fonts.dart';
import 'exclusions_test.dart' show answerRules, choose, exclusions, rules;
import 'no_duty_days_test.dart' show noDutyDays, noDutyRules;
import 'test_app.dart';

void main() {
  late DaydutyTestApp app;

  setUpAll(() async {
    await loadAppFonts();
    registerFallbackValue(const DaydutyRuleInput(member: ''));
  });
  setUp(() {
    app = DaydutyTestApp();
    answerRules(app, [
      ...noDutyRules,
      ...rules,
      DaydutyRule(
        id: 'r3',
        enabled: false,
        member: const DaydutyRule$Member(id: 's9', name: 'テスト 十郎'),
        start: DaydutyRule$Start(date: DateTime(2027, 1, 8)),
        end: DaydutyRule$End(date: DateTime(2027, 1, 9)),
        recurrence: 'RRULE:FREQ=MONTHLY;BYDAY=2FR;UNTIL=20270319',
      ),
    ]);
  });
  tearDown(() => app.dispose());

  Future<void> expectGolden(String name) => expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('goldens/$name.png'),
  );

  for (final (name, size) in [
    ('compact', const Size(412, 915)),
    ('expanded', const Size(1280, 900)),
  ]) {
    testWidgets('除外日の一覧 ($name)', (tester) async {
      await app.pump(tester, size: size, path: exclusions);

      await expectGolden('exclusions_$name');
    });

    testWidgets('除外日の変更 ($name)', (tester) async {
      await app.pump(tester, size: size, path: '$exclusions/r3/edit');

      await expectGolden('exclusion_edit_$name');
    });

    testWidgets('日直のない日の追加 ($name)', (tester) async {
      await app.pump(tester, size: size, path: '$noDutyDays/new');

      await expectGolden('no_duty_day_new_$name');
    });

    testWidgets('カスタムの毎週 ($name)', (tester) async {
      await app.pump(tester, size: size, path: '$noDutyDays/new');
      await choose(tester, '繰り返し', 'カスタム');
      await tester.tap(find.widgetWithText(FilterChip, '火'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilterChip, '木'));
      await tester.pumpAndSettle();

      await expectGolden('rule_custom_week_$name');
    });

    testWidgets('カスタムの毎月 ($name)', (tester) async {
      await app.pump(tester, size: size, path: '$noDutyDays/new');
      await choose(tester, '繰り返し', 'カスタム');
      await choose(tester, '週間', 'か月');

      await expectGolden('rule_custom_month_$name');
    });
  }

  testWidgets('除外日の一覧を読み込んでいるとき', (tester) async {
    when(() => app.mockApi.apiV1GroupsGroupIdDaydutyRulesGet(groupId: 'g1'))
        .thenAnswer((_) => Completer<chopper.Response<DaydutyRules>>().future);
    await app.pump(
      tester,
      size: const Size(412, 915),
      path: exclusions,
      settle: false,
    );
    await tester.pump(const Duration(milliseconds: 500));

    await expectGolden('exclusions_loading');
  });

  testWidgets('除外日の変更を読み込んでいるとき', (tester) async {
    when(() => app.mockApi.apiV1GroupsGroupIdDaydutyRulesGet(groupId: 'g1'))
        .thenAnswer((_) => Completer<chopper.Response<DaydutyRules>>().future);
    await app.pump(
      tester,
      size: const Size(412, 915),
      path: '$exclusions/r3/edit',
    );

    await expectGolden('exclusion_edit_loading');
  });

  testWidgets('除外日の追加で生徒を読み込んでいるとき', (tester) async {
    when(() => app.mockApi.apiV1GroupsGroupIdMembersGet(groupId: 'g1'))
        .thenAnswer((_) => Completer<chopper.Response<Members>>().future);
    await app.pump(tester, size: const Size(412, 915), path: '$exclusions/new');

    await expectGolden('exclusion_new_loading');
  });

  testWidgets('除外日の追加 (まだ選んでいない)', (tester) async {
    await app.pump(tester, size: const Size(412, 915), path: '$exclusions/new');

    await expectGolden('exclusion_new');
  });

  testWidgets('生徒を選ばずに除外日を保存したとき', (tester) async {
    await app.pump(tester, size: const Size(412, 915), path: '$exclusions/new');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    await expectGolden('exclusion_student_missing');
  });

  testWidgets('間隔と曜日を入れずに保存したとき', (tester) async {
    await app.pump(tester, size: const Size(412, 915), path: '$noDutyDays/new');
    await choose(tester, '繰り返し', 'カスタム');
    await tester.enterText(find.widgetWithText(TextField, '繰り返す間隔'), '');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    await expectGolden('rule_custom_missing');
  });

  testWidgets('繰り返しを選ぶとき', (tester) async {
    await app.pump(tester, size: const Size(412, 915), path: '$noDutyDays/new');
    await tester.tap(find.widgetWithText(TextField, '繰り返し'));
    await tester.pumpAndSettle();

    await expectGolden('rule_repeat_menu');
  });

  testWidgets('除外日の追加で日付を選ぶとき', (tester) async {
    await app.pump(tester, size: const Size(412, 915), path: '$exclusions/new');
    await tester.tap(find.widgetWithText(TextField, '開始日'));
    await tester.pumpAndSettle();

    await expectGolden('exclusion_date_picker');
  });

  testWidgets('除外日を保存できなかったとき', (tester) async {
    when(
      () => app.mockApi.apiV1GroupsGroupIdDaydutyRulesRuleIdPut(
        groupId: 'g1',
        ruleId: 'r1',
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async => response<DaydutyRule>(500));
    await app.pump(
      tester,
      size: const Size(412, 915),
      path: '$exclusions/r1/edit',
    );
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    await expectGolden('exclusion_save_failed');
  });

  testWidgets('除外日の削除の確認', (tester) async {
    await app.pump(
      tester,
      size: const Size(412, 915),
      path: '$exclusions/r1/edit',
    );
    await tester.tap(find.text('削除'));
    await tester.pumpAndSettle();

    await expectGolden('exclusion_delete');
  });

  testWidgets('日直のない日の一覧', (tester) async {
    await app.pump(tester, size: const Size(412, 915), path: noDutyDays);

    await expectGolden('no_duty_days');
  });

  testWidgets('日直のない日の変更', (tester) async {
    await app.pump(
      tester,
      size: const Size(412, 915),
      path: '$noDutyDays/n2/edit',
    );

    await expectGolden('no_duty_day_edit');
  });

  testWidgets('日直のない日の削除の確認', (tester) async {
    await app.pump(
      tester,
      size: const Size(412, 915),
      path: '$noDutyDays/n2/edit',
    );
    await tester.tap(find.text('削除'));
    await tester.pumpAndSettle();

    await expectGolden('no_duty_day_delete');
  });
}
