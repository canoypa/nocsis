import 'package:flutter_test/flutter_test.dart';
import 'package:nocsis/features/console/dayduty/rules/rule_schedule.dart';

void main() {
  group('API に送る形', () {
    test('繰り返さないときは、終了日の翌日を終わりにする', () {
      final input = RuleSchedule(
        repeat: RuleRepeat.none,
        start: DateTime(2026, 12, 21),
        end: DateTime(2026, 12, 25),
      ).toApi(member: 's1');

      expect(input.toJson(), {
        'member': 's1',
        'start': {'date': '2026-12-21'},
        'end': {'date': '2026-12-26'},
      });
    });

    test('毎週は、開始日の後の最初の回を始まりにし、終了日まで繰り返す', () {
      // 2026-12-14 は月曜日。最初の水曜日は 12/16
      final input = RuleSchedule(
        start: DateTime(2026, 12, 14),
        end: DateTime(2027, 3, 17),
        weekdays: {DateTime.wednesday, DateTime.friday},
      ).toApi(member: 's1');

      expect(input.toJson(), {
        'member': 's1',
        'start': {'date': '2026-12-16'},
        'end': {'date': '2026-12-17'},
        'recurrence': 'RRULE:FREQ=WEEKLY;BYDAY=WE,FR;UNTIL=20270317',
      });
    });

    test('開始日も終了日もなければ、繰り返しだけを送る', () {
      final input = const RuleSchedule(
        repeat: RuleRepeat.monthly,
        ordinal: -1,
        weekday: DateTime.friday,
      ).toApi(member: 's1');

      expect(input.toJson(), {
        'member': 's1',
        'recurrence': 'RRULE:FREQ=MONTHLY;BYDAY=-1FR',
      });
    });

    test('毎月の第何曜日の最初の回を始まりにする', () {
      // 2026年12月の第3水曜日は 12/16、2027年1月は 1/20
      final input = RuleSchedule(
        repeat: RuleRepeat.monthly,
        start: DateTime(2026, 12, 17),
        ordinal: 3,
        weekday: DateTime.wednesday,
      ).toApi(member: 's1');

      expect(input.start?.date, DateTime(2027, 1, 20));
    });
  });

  test('開始日から終了日までに1回も当たらなければ、そう分かる', () {
    final schedule = RuleSchedule(
      start: DateTime(2026, 12, 14),
      end: DateTime(2026, 12, 15),
      weekdays: {DateTime.wednesday},
    );

    expect(schedule.hasNoOccurrence, isTrue);
  });

  test('API の形から読み、同じ形に戻せる', () {
    final schedule = RuleSchedule.fromApi(
      start: DateTime(2026, 12, 16),
      end: DateTime(2026, 12, 17),
      recurrence: 'RRULE:FREQ=MONTHLY;BYDAY=3WE;UNTIL=20270317',
    );

    expect(schedule.repeat, RuleRepeat.monthly);
    expect(schedule.ordinal, 3);
    expect(schedule.weekday, DateTime.wednesday);
    expect(schedule.end, DateTime(2027, 3, 17));
    expect(
      schedule.toApi(member: 's1').recurrence,
      'RRULE:FREQ=MONTHLY;BYDAY=3WE;UNTIL=20270317',
    );
  });

  group('一覧に出す文', () {
    test('毎週は曜日を並べる', () {
      expect(
        const RuleSchedule(weekdays: {DateTime.sunday, DateTime.saturday})
            .recurrenceLabel,
        '毎週 土曜日、日曜日',
      );
    });

    test('毎月は第何曜日を言う', () {
      expect(
        const RuleSchedule(
          repeat: RuleRepeat.monthly,
          ordinal: 2,
          weekday: DateTime.friday,
        ).recurrenceLabel,
        '毎月 第2金曜日',
      );
    });

    test('期間の終わりは、始まりと同じ年なら年を省く', () {
      expect(
        RuleSchedule(
          repeat: RuleRepeat.none,
          start: DateTime(2026, 12, 21),
          end: DateTime(2026, 12, 25),
        ).periodLabel,
        '2026年12月21日 – 12月25日',
      );
      expect(
        RuleSchedule(
          repeat: RuleRepeat.none,
          start: DateTime(2026, 12, 24),
          end: DateTime(2027, 1, 7),
        ).periodLabel,
        '2026年12月24日 – 2027年1月7日',
      );
    });

    test('1日だけなら日付を1つ出す', () {
      expect(
        RuleSchedule(
          repeat: RuleRepeat.none,
          start: DateTime(2027, 1, 22),
          end: DateTime(2027, 1, 22),
        ).periodLabel,
        '2027年1月22日',
      );
    });
  });
}
