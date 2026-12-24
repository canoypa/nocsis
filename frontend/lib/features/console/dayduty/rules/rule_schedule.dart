import 'package:nocsis/features/console/dayduty/rules/rule_repeat.dart';
import 'package:nocsis/generated/api_client/api.swagger.dart';

DateTime _date(DateTime date) => DateTime(date.year, date.month, date.day);

DateTime _addDays(DateTime date, int days) =>
    DateTime(date.year, date.month, date.day + days);

int _daysBetween(DateTime from, DateTime to) => DateTime.utc(
  to.year,
  to.month,
  to.day,
).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

String _compact(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}'
    '${date.month.toString().padLeft(2, '0')}'
    '${date.day.toString().padLeft(2, '0')}';

String _full(DateTime date) => '${date.year}年${date.month}月${date.day}日';

String _range(DateTime from, DateTime to) =>
    '${_full(from)} – '
    '${from.year == to.year ? '${to.month}月${to.day}日' : _full(to)}';

/// 画面で入れる日付と繰り返し。日付は両端を含む。API の形 (iCalendar の DTSTART・DTEND・RRULE) との行き来を受け持つ
class RuleSchedule {
  /// 1回の始まりの日。繰り返すときは、この日以降で最初に当たる日が1回目になる
  final DateTime start;

  /// 1回の終わりの日。[start] より前にはならない
  final DateTime end;

  /// 繰り返さなければ null
  final RuleRepeat? repeat;

  /// 繰り返しの終わり。この日までに始まる回まで。なければいつまでも
  final DateTime? until;

  const RuleSchedule({
    required this.start,
    required this.end,
    this.repeat,
    this.until,
  });

  const RuleSchedule.oneDay(DateTime date, {this.repeat, this.until})
    : start = date,
      end = date;

  /// API の決まりから作る。開始日のない繰り返しは、[today] までで最後に当たった日を1回とする
  factory RuleSchedule.fromApi({
    DateTime? start,
    DateTime? end,
    String? recurrence,
    required DateTime today,
  }) {
    if (recurrence == null) {
      final first = _date(start ?? today);
      return RuleSchedule(
        start: first,
        end: end == null ? first : _addDays(end, -1),
      );
    }
    final parts = recurrenceParts(recurrence);
    final until = switch (parts['UNTIL']) {
      final value? when value.length >= 8 => DateTime(
        int.parse(value.substring(0, 4)),
        int.parse(value.substring(4, 6)),
        int.parse(value.substring(6, 8)),
      ),
      _ => null,
    };
    final first = start == null
        ? _lastMatch(
            parts,
            until != null && until.isBefore(today) ? until : today,
          )
        : _date(start);
    return RuleSchedule(
      start: first,
      end: end == null ? first : _addDays(end, -1),
      repeat: RuleRepeat.fromParts(parts, first),
      until: until,
    );
  }

  static DateTime _lastMatch(Map<String, String> parts, DateTime from) {
    // 開始日のない決まりは毎週か毎月なので、1年あれば必ず当たる
    for (var i = 0; i < 366; i++) {
      final date = _addDays(from, -i);
      if (matchesParts(parts, date)) return date;
    }
    return from;
  }

  /// 始まりの日を動かす。1回の長さは変えない
  RuleSchedule withStart(DateTime start) => RuleSchedule(
    start: start,
    end: _addDays(start, _daysBetween(this.start, end)),
    repeat: repeat?.moved(this.start, start),
    until: until,
  );

  RuleSchedule withEnd(DateTime end) =>
      RuleSchedule(start: start, end: end, repeat: repeat, until: until);

  /// 繰り返さないなら、繰り返しの終わりも外す
  RuleSchedule withRepeat(RuleRepeat? repeat) => RuleSchedule(
    start: start,
    end: end,
    repeat: repeat,
    until: repeat == null ? null : until,
  );

  RuleSchedule withUntil(DateTime? until) =>
      RuleSchedule(start: start, end: end, repeat: repeat, until: until);

  /// 1回目の始まりの日
  DateTime get firstOccurrence {
    final weekdays = repeat?.weekdays ?? const {};
    if (weekdays.isEmpty) return start;
    return [for (var i = 0; i < 7; i++) _addDays(start, i)]
        .firstWhere((date) => weekdays.contains(date.weekday));
  }

  /// 1回目より前に繰り返しが終わる。1回も当たらないので、保存しない
  bool get endsBeforeFirst => until != null && until!.isBefore(firstOccurrence);

  /// API に送る形。[endsBeforeFirst] でないときだけ呼ぶ
  DaydutyRuleInput toApi({String? member, String? summary}) {
    // RFC 5545 では、繰り返しの DTSTART は最初の回にする
    final first = firstOccurrence;
    final until = this.until;
    return DaydutyRuleInput(
      member: member,
      summary: summary,
      start: DaydutyRuleInput$Start(date: first),
      end: DaydutyRuleInput$End(
        date: _addDays(first, _daysBetween(start, end) + 1),
      ),
      recurrence: switch (repeat) {
        final repeat? => [
          'RRULE:${repeat.recurrenceOf(first)}',
          if (until != null) 'UNTIL=${_compact(until)}',
        ].join(';'),
        null => null,
      },
    );
  }

  /// 繰り返し。2日以上続く回は、その長さも言う。繰り返さなければ null
  String? get recurrenceLabel {
    final repeat = this.repeat;
    if (repeat == null) return null;
    final days = _daysBetween(start, end) + 1;
    return '${repeat.labelOf(start)}${days > 1 ? 'から$days日間' : ''}';
  }

  /// 期間。繰り返すときは、[today] より後に始まるか、終わりがあるときだけ
  String? periodLabel({required DateTime today}) {
    if (repeat == null) return _dates;
    final until = this.until;
    return switch ((start.isAfter(today), until)) {
      (true, final until?) => _range(start, until),
      (true, null) => '${_full(start)}から',
      (false, final until?) => '${_full(until)}まで',
      (false, null) => null,
    };
  }

  String get _dates => start == end ? _full(start) : _range(start, end);

  /// 何の日か。繰り返しか、繰り返さなければ日付
  String get label => recurrenceLabel ?? _dates;
}
