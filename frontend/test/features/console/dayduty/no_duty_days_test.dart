import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocsis/components/problem_notice.dart';
import 'package:nocsis/features/console/dayduty/rules/rules_provider.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/routes/router.dart';

import 'exclusions_test.dart' show answerRules, choose, rules;
import 'test_app.dart';

const noDutyDays = '$location/no_duty_days';

/// 土日と冬休み。生徒ごとの除外日 [rules] も混ぜて返す
final noDutyRules = [
  const DaydutyRule(
    id: 'n1',
    enabled: true,
    recurrence: 'RRULE:FREQ=WEEKLY;BYDAY=SA,SU',
  ),
  DaydutyRule(
    id: 'n2',
    enabled: true,
    summary: '冬休み',
    start: DaydutyRule$Start(date: DateTime(2026, 12, 24)),
    end: DaydutyRule$End(date: DateTime(2027, 1, 8)),
  ),
];

void main() {
  late DaydutyTestApp app;

  setUpAll(() {
    registerFallbackValue(const DaydutyRuleInput());
    registerFallbackValue(const DaydutyRulePatchJson(enabled: true));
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
    expect(find.text('毎週土曜日、日曜日'), findsOneWidget);
    expect(find.text('冬休み'), findsOneWidget);
    expect(find.text('2026年12月24日 – 2027年1月7日'), findsOneWidget);
    expect(find.text('テスト 三郎'), findsNothing);
  });

  group('一覧のスイッチ', () {
    Finder switchOf(String title) => find.descendant(
      of: find.widgetWithText(ListTile, title),
      matching: find.byType(Switch),
    );
    bool isOn(WidgetTester tester, String title) =>
        tester.widget<Switch>(switchOf(title)).value;
    List<DaydutyRule> withWinter({required bool enabled}) => [
      noDutyRules.first,
      noDutyRules.last.copyWith(enabled: enabled),
    ];
    // 送った向きを順に残し、[results] の順に答える
    List<bool> answerPatch(List<Future<bool>> results) {
      final sent = <bool>[];
      when(
        () => app.mockApi.apiV1GroupsGroupIdDaydutyRulesRuleIdPatch(
          groupId: 'g1',
          ruleId: 'n2',
          body: any(named: 'body'),
        ),
      ).thenAnswer((invocation) async {
        final body = invocation.namedArguments[#body] as DaydutyRulePatchJson;
        sent.add(body.enabled);
        if (!await results[sent.length - 1]) {
          return response<DaydutyRule>(500);
        }
        final rules = withWinter(enabled: body.enabled);
        answerRules(app, rules);
        return response(200, rules.last);
      });
      return sent;
    }

    testWidgets('押すと、変更の画面を開かずに使うかどうかだけを送る', (tester) async {
      final sent = answerPatch([Future.value(true)]);
      await app.pump(tester, path: noDutyDays);
      expect(isOn(tester, '冬休み'), isTrue);

      await tester.tap(switchOf('冬休み'));
      await tester.pumpAndSettle();

      expect(sent, [false]);
      expect(app.currentLocation, noDutyDays);
      expect(isOn(tester, '冬休み'), isFalse);
      expect(isOn(tester, '毎週土曜日、日曜日'), isTrue);
    });

    testWidgets('保存できなければ、元の向きに戻して知らせる', (tester) async {
      answerPatch([Future.value(false)]);
      await app.pump(tester, path: noDutyDays);

      await tester.tap(switchOf('冬休み'));
      await tester.pumpAndSettle();

      expect(isOn(tester, '冬休み'), isTrue);
      expect(find.text('問題が発生しました。'), findsOneWidget);
    });

    testWidgets('続けて押すと、前の保存を待ってから送り、最後の向きになる', (tester) async {
      final first = Completer<bool>();
      final sent = answerPatch([first.future, Future.value(true)]);
      await app.pump(tester, path: noDutyDays);

      await tester.tap(switchOf('冬休み'));
      await tester.pump();
      await tester.tap(switchOf('冬休み'));
      await tester.pump();
      expect(sent, [false]);
      expect(isOn(tester, '冬休み'), isTrue);

      first.complete(true);
      await tester.pumpAndSettle();
      expect(sent, [false, true]);
      expect(isOn(tester, '冬休み'), isTrue);
    });

    testWidgets('保存中に戻ろうとすると、結果を待ち、失敗していれば留まって知らせる', (tester) async {
      final result = Completer<bool>();
      answerPatch([result.future]);
      await app.pump(tester, path: noDutyDays);

      await tester.tap(switchOf('冬休み'));
      await tester.pump();
      await tester.tap(find.byIcon(Symbols.arrow_back));
      await tester.pump(const Duration(seconds: 1));
      expect(app.currentLocation, noDutyDays);

      result.complete(false);
      await tester.pumpAndSettle();
      expect(app.currentLocation, noDutyDays);
      expect(find.text('問題が発生しました。'), findsOneWidget);
    });

    testWidgets('失敗した後の読み直しも失敗しても、保存の失敗を知らせる', (tester) async {
      answerPatch([Future.value(false)]);
      await app.pump(tester, path: noDutyDays);
      when(() => app.mockApi.apiV1GroupsGroupIdDaydutyRulesGet(groupId: 'g1'))
          .thenAnswer((_) async => response(500));

      await tester.tap(switchOf('冬休み'));
      await tester.pumpAndSettle();

      expect(find.byType(ProblemNotice), findsOneWidget);
    });

    testWidgets('続けて押した前の保存だけが失敗したら、最後の向きになり、失敗を知らせない', (tester) async {
      final first = Completer<bool>();
      answerPatch([first.future, Future.value(true)]);
      await app.pump(tester, path: noDutyDays);
      await tester.tap(switchOf('冬休み'));
      await tester.pump();
      await tester.tap(switchOf('冬休み'));
      await tester.pump();

      first.complete(false);
      await tester.pumpAndSettle();

      expect(isOn(tester, '冬休み'), isTrue);
      expect(find.byType(ProblemNotice), findsNothing);
    });

    testWidgets('続けて押した後の保存だけが失敗したら、前に保存できた向きを出す', (tester) async {
      final second = Completer<bool>();
      answerPatch([Future.value(true), second.future]);
      await app.pump(tester, path: noDutyDays);
      await tester.tap(switchOf('冬休み'));
      await tester.pumpAndSettle();
      await tester.tap(switchOf('冬休み'));
      await tester.pumpAndSettle();
      expect(isOn(tester, '冬休み'), isTrue);

      second.complete(false);
      await tester.pumpAndSettle();
      expect(isOn(tester, '冬休み'), isFalse);
      expect(find.byType(ProblemNotice), findsOneWidget);
    });

    testWidgets('保存中にほかの決まりが上に加わっても、失敗を知らせる', (tester) async {
      final result = Completer<bool>();
      answerPatch([result.future]);
      await app.pump(tester, path: noDutyDays);
      await tester.tap(switchOf('冬休み'));
      await tester.pump();

      answerRules(app, [
        const DaydutyRule(id: 'n0', enabled: true, summary: '面談日'),
        ...noDutyRules,
      ]);
      app.container.invalidate(daydutyRuleListProvider('g1'));
      await tester.pumpAndSettle();
      expect(find.text('面談日'), findsOneWidget);
      expect(isOn(tester, '冬休み'), isFalse);

      result.complete(false);
      await tester.pumpAndSettle();
      expect(find.text('問題が発生しました。'), findsOneWidget);
    });

    testWidgets('保存中に行を押してからブラウザの戻るで離れると、変更の画面を開かずに戻る', (tester) async {
      final result = Completer<bool>();
      answerPatch([result.future]);
      await app.pump(tester, path: noDutyDays);
      await tester.tap(switchOf('冬休み'));
      await tester.pump();

      await tester.tap(find.text('毎週土曜日、日曜日'));
      await tester.pump();
      app.container.read(routerProvider).go(location);
      await tester.pump();
      result.complete(true);
      await tester.pumpAndSettle();

      expect(app.currentLocation, location);
    });

    testWidgets('保存中に行を押してから戻ると、変更の画面を開かずに戻る', (tester) async {
      final result = Completer<bool>();
      answerPatch([result.future]);
      await app.pump(tester, path: noDutyDays);
      await tester.tap(switchOf('冬休み'));
      await tester.pump();

      await tester.tap(find.text('毎週土曜日、日曜日'));
      await tester.pump();
      await tester.tap(find.byIcon(Symbols.arrow_back));
      await tester.pump();
      result.complete(true);
      await tester.pumpAndSettle();

      expect(app.currentLocation, location);
    });

    testWidgets('保存中に行を押すと、結果を待ち、失敗していれば変更の画面を開かない', (tester) async {
      final result = Completer<bool>();
      answerPatch([result.future]);
      await app.pump(tester, path: noDutyDays);
      await tester.tap(switchOf('冬休み'));
      await tester.pump();

      await tester.tap(find.text('毎週土曜日、日曜日'));
      await tester.pump(const Duration(seconds: 1));
      expect(app.currentLocation, noDutyDays);

      result.complete(false);
      await tester.pumpAndSettle();
      expect(app.currentLocation, noDutyDays);
      expect(find.text('問題が発生しました。'), findsOneWidget);
    });

    testWidgets('どの決まりのスイッチかを読み上げられる', (tester) async {
      final handle = tester.ensureSemantics();
      await app.pump(tester, path: noDutyDays);

      expect(
        tester.getSemantics(switchOf('冬休み')),
        isSemantics(
          label: '冬休み、2026年12月24日 – 2027年1月7日',
          hasToggledState: true,
          isToggled: true,
        ),
      );
      handle.dispose();
    });
  });

  testWidgets('名前を入れて毎月の日にちを選ぶと、生徒を指さずに送る', (tester) async {
    when(
      () => app.mockApi.apiV1GroupsGroupIdDaydutyRulesPost(
        groupId: 'g1',
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async => response(201, noDutyRules.first));
    await app.pump(tester, path: noDutyDays);
    await tester.tap(find.text('追加'));
    await tester.pumpAndSettle();

    expect(find.text('日直のない日の追加'), findsOneWidget);
    expect(find.byType(DropdownMenu<String>), findsNothing);
    await tester.enterText(find.widgetWithText(TextField, '名前（任意）'), ' 学校の休み ');
    await choose(tester, '繰り返し', '毎月11日');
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
      'start': {'date': '2026-12-11'},
      'end': {'date': '2026-12-12'},
      'recurrence': 'RRULE:FREQ=MONTHLY;BYMONTHDAY=11',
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

    await tester.enterText(find.widgetWithText(TextField, '名前（任意）'), '');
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
