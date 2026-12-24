import 'package:flutter/foundation.dart';

/// 繰り返す間隔の単位
enum RepeatUnit {
  day('日', 'DAILY'),
  week('週間', 'WEEKLY'),
  month('か月', 'MONTHLY'),
  year('年', 'YEARLY');

  final String label;

  /// RRULE の FREQ
  final String frequency;

  const RepeatUnit(this.label, this.frequency);
}

/// 月の中の日を、開始日の何で決めるか
enum MonthlyOn {
  /// 日にち。24日
  day,

  /// 月の最後の日
  lastDay,

  /// 何番目の曜日か。第4木曜日
  weekday,

  /// 最後の曜日。最終木曜日
  lastWeekday;

  /// [date] を言い表せる決め方。29日からは、ない月があるので「第5」は使わない。
  /// 31日も同じ理由で、日にちでは決めない
  static List<MonthlyOn> of(DateTime date) {
    final lastDay = _addDays(date, 1).month != date.month;
    final lastWeekday = _addDays(date, 7).month != date.month;
    return [
      if (date.day < 31) day,
      if (lastDay) MonthlyOn.lastDay,
      if (date.day < 29) weekday,
      if (lastWeekday) MonthlyOn.lastWeekday,
    ];
  }

  String labelOf(DateTime date) => switch (this) {
    day => '${date.day}日',
    lastDay => '末日',
    weekday => '第${_ordinalOf(date)}${weekdayName(date.weekday)}',
    lastWeekday => '最終${weekdayName(date.weekday)}',
  };

  String _partOf(DateTime date) => switch (this) {
    day => 'BYMONTHDAY=${date.day}',
    lastDay => 'BYMONTHDAY=-1',
    weekday => 'BYDAY=${_ordinalOf(date)}${_byDayCodes[date.weekday - 1]}',
    lastWeekday => 'BYDAY=-1${_byDayCodes[date.weekday - 1]}',
  };

  static int _ordinalOf(DateTime date) => (date.day - 1) ~/ 7 + 1;
}

/// 曜日の短い名前。DateTime.weekday (月曜が 1) の順
const weekdayNames = ['月', '火', '水', '木', '金', '土', '日'];

String weekdayName(int weekday) => '${weekdayNames[weekday - 1]}曜日';

const _byDayCodes = ['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU'];

DateTime _addDays(DateTime date, int days) =>
    DateTime(date.year, date.month, date.day + days);

/// 繰り返し方。日にちや月は持たず、開始日と合わせて決まる
@immutable
class RuleRepeat {
  /// いくつの [unit] ごとか。1 以上
  final int interval;
  final RepeatUnit unit;

  /// 当たる曜日。DateTime.weekday の値。[RepeatUnit.week] のときだけ中身がある
  final Set<int> weekdays;

  /// [RepeatUnit.month] のときだけある
  final MonthlyOn? monthlyOn;

  const RuleRepeat.daily({this.interval = 1})
    : unit = RepeatUnit.day,
      weekdays = const {},
      monthlyOn = null;

  const RuleRepeat.weekly(this.weekdays, {this.interval = 1})
    : unit = RepeatUnit.week,
      monthlyOn = null;

  const RuleRepeat.monthly(MonthlyOn this.monthlyOn, {this.interval = 1})
    : unit = RepeatUnit.month,
      weekdays = const {};

  const RuleRepeat.yearly({this.interval = 1})
    : unit = RepeatUnit.year,
      weekdays = const {},
      monthlyOn = null;

  /// [unit] ごとに [start] から繰り返す、初めの形。曜日はまだ選んでいない
  factory RuleRepeat.every(
    RepeatUnit unit,
    DateTime start, {
    int interval = 1,
  }) => switch (unit) {
    .day => .daily(interval: interval),
    .week => .weekly(const {}, interval: interval),
    .month => .monthly(MonthlyOn.of(start).first, interval: interval),
    .year => .yearly(interval: interval),
  };

  /// [start] から始まる、よくある繰り返し
  static List<RuleRepeat> commonOf(DateTime start) => [
    .weekly({start.weekday}),
    for (final on in MonthlyOn.of(start)) .monthly(on),
    const .yearly(),
  ];

  RuleRepeat withInterval(int interval) => switch (unit) {
    .day => .daily(interval: interval),
    .week => .weekly(weekdays, interval: interval),
    .month => .monthly(monthlyOn!, interval: interval),
    .year => .yearly(interval: interval),
  };

  /// 開始日を [from] から [to] に動かしたときの繰り返し。開始日で決まっていた曜日や日を、新しい開始日に合わせる
  RuleRepeat moved(DateTime from, DateTime to) {
    if (unit == .week && setEquals(weekdays, {from.weekday})) {
      return .weekly({to.weekday}, interval: interval);
    }
    if (monthlyOn case final on?) {
      final options = MonthlyOn.of(to);
      if (options.contains(on)) return this;
      final near = switch (on) {
        .day || .lastDay => <MonthlyOn>[.day, .lastDay],
        .weekday || .lastWeekday => <MonthlyOn>[.weekday, .lastWeekday],
      };
      return .monthly(near.firstWhere(options.contains), interval: interval);
    }
    return this;
  }

  /// [start] から始めるときの文。「毎週火曜日、木曜日」「2か月ごとの24日」
  String labelOf(DateTime start) {
    final when = switch (unit) {
      .day => '',
      .week => [
        for (var day = 1; day <= 7; day++)
          if (weekdays.contains(day)) weekdayName(day),
      ].join('、'),
      .month => monthlyOn!.labelOf(start),
      .year => '${start.month}月${start.day}日',
    };
    if (interval > 1) {
      final every = '$interval${unit.label}ごと';
      return when.isEmpty ? every : '$everyの$when';
    }
    return switch (unit) {
      .day => '毎日',
      .week => '毎週$when',
      .month => '毎月$when',
      .year => '毎年$when',
    };
  }

  /// [start] から始めるときの、RRULE の終わりを除いた中身
  String recurrenceOf(DateTime start) => [
    'FREQ=${unit.frequency}',
    if (interval > 1) 'INTERVAL=$interval',
    if (unit == .week)
      'BYDAY=${[for (var day = 1; day <= 7; day++)
        if (weekdays.contains(day)) _byDayCodes[day - 1]].join(',')}',
    ?monthlyOn?._partOf(start),
  ].join(';');

  /// RRULE から作る。[start] は、繰り返しに当たる日のどれか。画面で作れない部分は読まない
  factory RuleRepeat.fromParts(Map<String, String> parts, DateTime start) {
    final interval = int.tryParse(parts['INTERVAL'] ?? '') ?? 1;
    final days = (parts['BYDAY'] ?? '').split(',');
    return switch (parts['FREQ']) {
      'DAILY' => .daily(interval: interval),
      'MONTHLY' => .monthly(switch ((days.first, parts['BYMONTHDAY'])) {
        (_, '-1' || '31') => .lastDay,
        (_, _?) => .day,
        (final day, _) when day.startsWith(RegExp('-1|5')) => .lastWeekday,
        _ => .weekday,
      }, interval: interval),
      'YEARLY' => .yearly(interval: interval),
      _ => .weekly({
        for (final (index, code) in _byDayCodes.indexed)
          if (days.contains(code)) index + 1,
      }, interval: interval),
    };
  }

  @override
  bool operator ==(Object other) =>
      other is RuleRepeat &&
      other.interval == interval &&
      other.unit == unit &&
      other.monthlyOn == monthlyOn &&
      setEquals(other.weekdays, weekdays);

  @override
  int get hashCode =>
      Object.hash(interval, unit, monthlyOn, Object.hashAllUnordered(weekdays));
}

/// 繰り返しの1行 (`RRULE:FREQ=…;…`) を、項目ごとに分ける
Map<String, String> recurrenceParts(String recurrence) => {
  for (final part in recurrence.replaceFirst('RRULE:', '').split(';'))
    if (part.split('=') case [final key, final value]) key: value,
};

/// [parts] の曜日や日にちに [date] が当たるか。間隔は見ない
bool matchesParts(Map<String, String> parts, DateTime date) {
  final code = _byDayCodes[date.weekday - 1];
  final nth = MonthlyOn._ordinalOf(date);
  final last = MonthlyOn.of(date);
  final days = parts['BYDAY']?.split(',');
  final monthDay = parts['BYMONTHDAY'];
  return (days == null ||
          days.contains(code) ||
          days.contains('$nth$code') ||
          (last.contains(MonthlyOn.lastWeekday) && days.contains('-1$code'))) &&
      (monthDay == null ||
          monthDay == '${date.day}' ||
          (monthDay == '-1' && last.contains(MonthlyOn.lastDay)));
}
