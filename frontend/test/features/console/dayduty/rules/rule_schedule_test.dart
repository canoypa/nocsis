import 'package:flutter_test/flutter_test.dart';
import 'package:nocsis/features/console/dayduty/rules/rule_repeat.dart';
import 'package:nocsis/features/console/dayduty/rules/rule_schedule.dart';

/// 木曜日
final today = DateTime(2026, 12, 24);

List<String> optionsOf(DateTime start) => [
  for (final repeat in RuleRepeat.commonOf(start)) repeat.labelOf(start),
];

void main() {
  group('開始日から作る繰り返し', () {
    test('曜日、日にち、何番目の曜日、月日を並べる', () {
      expect(optionsOf(today), ['毎週木曜日', '毎月24日', '毎月第4木曜日', '毎年12月24日']);
    });

    test('最後の週の日は、最終の曜日も選べる', () {
      expect(optionsOf(DateTime(2026, 12, 25)), [
        '毎週金曜日',
        '毎月25日',
        '毎月第4金曜日',
        '毎月最終金曜日',
        '毎年12月25日',
      ]);
    });

    test('30日までの月末は、日にちと末日のどちらも選べる', () {
      expect(optionsOf(DateTime(2027, 4, 30)), [
        '毎週金曜日',
        '毎月30日',
        '毎月末日',
        '毎月最終金曜日',
        '毎年4月30日',
      ]);
    });

    test('31日は、末日だけにする', () {
      expect(optionsOf(DateTime(2026, 12, 31)), [
        '毎週木曜日',
        '毎月末日',
        '毎月最終木曜日',
        '毎年12月31日',
      ]);
    });
  });

  group('API に送る形', () {
    test('繰り返さないときは、終了日の翌日を終わりにする', () {
      final input = RuleSchedule(
        start: DateTime(2026, 12, 21),
        end: DateTime(2026, 12, 25),
      ).toApi(member: 's1', summary: '合宿');

      expect(input.toJson(), {
        'member': 's1',
        'summary': '合宿',
        'start': {'date': '2026-12-21'},
        'end': {'date': '2026-12-26'},
      });
    });

    test('開始日が曜日に合わなければ、その後の最初の回を始まりにする', () {
      final input = RuleSchedule.oneDay(
        today,
        repeat: const RuleRepeat.weekly({
          DateTime.tuesday,
          DateTime.wednesday,
        }, interval: 2),
        until: DateTime(2027, 3, 17),
      ).toApi();

      expect(input.toJson(), {
        'start': {'date': '2026-12-29'},
        'end': {'date': '2026-12-30'},
        'recurrence': 'RRULE:FREQ=WEEKLY;INTERVAL=2;BYDAY=TU,WE;UNTIL=20270317',
      });
    });

    test('2日以上の回は、長さを保って繰り返す', () {
      final input = RuleSchedule(
        start: today,
        end: DateTime(2026, 12, 25),
        repeat: const RuleRepeat.monthly(MonthlyOn.weekday),
      ).toApi();

      expect(input.toJson(), {
        'start': {'date': '2026-12-24'},
        'end': {'date': '2026-12-26'},
        'recurrence': 'RRULE:FREQ=MONTHLY;BYDAY=4TH',
      });
    });

    for (final (name, start, repeat, recurrence) in [
      ('日', today, const RuleRepeat.daily(interval: 3), 'DAILY;INTERVAL=3'),
      (
        '日にち',
        today,
        const RuleRepeat.monthly(MonthlyOn.day),
        'MONTHLY;BYMONTHDAY=24',
      ),
      (
        '末日',
        DateTime(2026, 12, 31),
        const RuleRepeat.monthly(MonthlyOn.lastDay),
        'MONTHLY;BYMONTHDAY=-1',
      ),
      (
        '最終の曜日',
        DateTime(2026, 12, 31),
        const RuleRepeat.monthly(MonthlyOn.lastWeekday),
        'MONTHLY;BYDAY=-1TH',
      ),
      ('年', today, const RuleRepeat.yearly(), 'YEARLY'),
    ]) {
      test('$nameで決める繰り返しを送り、同じ繰り返しに読み戻す', () {
        final input = RuleSchedule.oneDay(start, repeat: repeat).toApi();
        final read = RuleSchedule.fromApi(
          start: input.start?.date,
          end: input.end?.date,
          recurrence: input.recurrence,
          today: today,
        );

        expect(input.recurrence, 'RRULE:FREQ=$recurrence');
        expect(read.repeat, repeat);
        expect((read.start, read.end, read.until), (start, start, null));
      });
    }
  });

  group('開始日のない決まりは、今日までで最後に当たった日から読む', () {
    for (final (recurrence, start, label) in [
      ('FREQ=WEEKLY;BYDAY=SA,SU', DateTime(2026, 12, 20), '毎週土曜日、日曜日'),
      ('FREQ=WEEKLY;BYDAY=TH', today, '毎週木曜日'),
      ('FREQ=MONTHLY;BYDAY=2FR', DateTime(2026, 12, 11), '毎月第2金曜日'),
      ('FREQ=MONTHLY;BYDAY=-1FR', DateTime(2026, 11, 27), '毎月最終金曜日'),
      ('FREQ=WEEKLY;BYDAY=TH;UNTIL=20261201', DateTime(2026, 11, 26), '毎週木曜日'),
    ]) {
      test(recurrence, () {
        final schedule = RuleSchedule.fromApi(
          recurrence: 'RRULE:$recurrence',
          today: today,
        );

        expect(schedule.start, start);
        expect(schedule.end, start);
        expect(schedule.recurrenceLabel, label);
        expect(schedule.toApi().recurrence, 'RRULE:$recurrence');
      });
    }
  });

  group('開始日を動かしたとき', () {
    test('終了日も同じだけ動かす', () {
      final moved = RuleSchedule(
        start: today,
        end: DateTime(2026, 12, 26),
      ).withStart(DateTime(2027, 1, 30));

      expect(moved.end, DateTime(2027, 2, 1));
    });

    for (final (name, repeat, to, label) in [
      (
        '開始日の曜日だけの毎週は、新しい曜日にする',
        const RuleRepeat.weekly({DateTime.thursday}),
        DateTime(2026, 12, 25),
        '毎週金曜日',
      ),
      (
        'ほかの曜日も選んでいれば、曜日を変えない',
        const RuleRepeat.weekly({DateTime.tuesday, DateTime.thursday}),
        DateTime(2026, 12, 25),
        '毎週火曜日、木曜日',
      ),
      (
        '日にちで決める毎月は、31日なら末日にする',
        const RuleRepeat.monthly(MonthlyOn.day, interval: 2),
        DateTime(2026, 12, 31),
        '2か月ごとの末日',
      ),
      (
        '何番目の曜日で決める毎月は、29日からは最終にする',
        const RuleRepeat.monthly(MonthlyOn.weekday),
        DateTime(2026, 12, 29),
        '毎月最終火曜日',
      ),
    ]) {
      test(name, () {
        final moved = RuleSchedule.oneDay(today, repeat: repeat).withStart(to);

        expect(moved.recurrenceLabel, label);
      });
    }
  });

  test('1回目より前に終わる繰り返しは、そう分かる', () {
    RuleSchedule until(DateTime date) => RuleSchedule.oneDay(
      today,
      repeat: const RuleRepeat.weekly({DateTime.monday}),
      until: date,
    );

    expect(until(DateTime(2026, 12, 27)).endsBeforeFirst, isTrue);
    expect(until(DateTime(2026, 12, 28)).endsBeforeFirst, isFalse);
  });

  group('一覧に出す文', () {
    for (final (repeat, label) in [
      (const RuleRepeat.daily(), '毎日'),
      (const RuleRepeat.daily(interval: 3), '3日ごと'),
      (
        const RuleRepeat.weekly({DateTime.sunday, DateTime.saturday}),
        '毎週土曜日、日曜日',
      ),
      (const RuleRepeat.weekly({DateTime.thursday}, interval: 2), '2週間ごとの木曜日'),
      (const RuleRepeat.yearly(interval: 2), '2年ごとの12月24日'),
    ]) {
      test(label, () {
        expect(
          RuleSchedule.oneDay(today, repeat: repeat).recurrenceLabel,
          label,
        );
      });
    }

    test('2日以上続く回は、その長さも言う', () {
      expect(
        RuleSchedule(
          start: today,
          end: DateTime(2026, 12, 26),
          repeat: const RuleRepeat.yearly(),
        ).recurrenceLabel,
        '毎年12月24日から3日間',
      );
    });

    const weekly = RuleRepeat.weekly({DateTime.wednesday});
    for (final (name, schedule, label) in [
      (
        '繰り返さなければ、同じ年の終わりは年を省く',
        RuleSchedule(
          start: DateTime(2026, 12, 21),
          end: DateTime(2026, 12, 25),
        ),
        '2026年12月21日 – 12月25日',
      ),
      (
        '繰り返さず年をまたぐなら、どちらも年を書く',
        RuleSchedule(start: today, end: DateTime(2027, 1, 7)),
        '2026年12月24日 – 2027年1月7日',
      ),
      ('1日だけなら日付を1つ出す', RuleSchedule.oneDay(today), '2026年12月24日'),
      (
        '始まっている繰り返しは出さない',
        RuleSchedule.oneDay(DateTime(2026, 12, 23), repeat: weekly),
        null,
      ),
      (
        '始まっていて終わりのある繰り返しは、終わりだけ出す',
        RuleSchedule.oneDay(
          DateTime(2026, 12, 23),
          repeat: weekly,
          until: DateTime(2027, 3, 17),
        ),
        '2027年3月17日まで',
      ),
      (
        'まだ始まっていない繰り返しは、始まりを出す',
        RuleSchedule.oneDay(DateTime(2027, 1, 13), repeat: weekly),
        '2027年1月13日から',
      ),
      (
        'まだ始まっていなくて終わりのある繰り返しは、両方出す',
        RuleSchedule.oneDay(
          DateTime(2027, 1, 13),
          repeat: weekly,
          until: DateTime(2027, 3, 17),
        ),
        '2027年1月13日 – 3月17日',
      ),
    ]) {
      test('期間: $name', () {
        expect(schedule.periodLabel(today: today), label);
      });
    }
  });
}
