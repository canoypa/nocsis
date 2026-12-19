import 'package:nocsis/generated/api_client/api.swagger.dart';

/// 繰り返しの種類。画面で選べるものだけ
enum RuleRepeat {
  weekly('毎週'),
  monthly('毎月'),
  none('繰り返さない');

  final String label;

  const RuleRepeat(this.label);
}

/// 曜日の名前。DateTime.weekday (月曜が 1) の順
const weekdayNames = ['月', '火', '水', '木', '金', '土', '日'];

/// 毎月の何番目の曜日か。-1 は最後
const monthlyOrdinals = [1, 2, 3, 4, -1];

String ordinalLabel(int ordinal) => ordinal == -1 ? '最終' : '第$ordinal';

const _byDayCodes = ['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU'];

DateTime _date(DateTime date) => DateTime(date.year, date.month, date.day);

DateTime _addDays(DateTime date, int days) =>
    DateTime(date.year, date.month, date.day + days);

String _compact(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}'
    '${date.month.toString().padLeft(2, '0')}'
    '${date.day.toString().padLeft(2, '0')}';

/// 画面で入れる日付と繰り返し。日付は両端を含む。API の形 (iCalendar の DTSTART・DTEND・RRULE) との行き来を受け持つ
class RuleSchedule {
  final RuleRepeat repeat;

  /// 始まりの日。繰り返すときは、この日以降の最初の回から。なければいつからでも
  final DateTime? start;

  /// 終わりの日 (この日を含む)。繰り返すときは、この日までの回まで。なければいつまでも
  final DateTime? end;

  /// 毎週の曜日。DateTime.weekday の値
  final Set<int> weekdays;

  /// 毎月の何番目か。[monthlyOrdinals] のどれか
  final int ordinal;

  /// 毎月の曜日。DateTime.weekday の値
  final int weekday;

  /// 名前。除外日の画面では入れないが、置き換えで消さないよう持ち回る
  final String? summary;

  const RuleSchedule({
    this.repeat = RuleRepeat.weekly,
    this.start,
    this.end,
    this.weekdays = const {},
    this.ordinal = 1,
    this.weekday = DateTime.monday,
    this.summary,
  });

  /// API の決まりから作る。この画面で作れない繰り返しは、毎週の曜日なしとして読む
  factory RuleSchedule.fromApi({
    DateTime? start,
    DateTime? end,
    String? recurrence,
    String? summary,
  }) {
    if (recurrence == null) {
      return RuleSchedule(
        summary: summary,
        repeat: RuleRepeat.none,
        start: start == null ? null : _date(start),
        end: end == null ? null : _addDays(end, -1),
      );
    }
    final parts = {
      for (final part in recurrence.replaceFirst('RRULE:', '').split(';'))
        if (part.split('=') case [final key, final value]) key: value,
    };
    final until = switch (parts['UNTIL']) {
      final value? when value.length >= 8 => DateTime(
        int.parse(value.substring(0, 4)),
        int.parse(value.substring(4, 6)),
        int.parse(value.substring(6, 8)),
      ),
      _ => null,
    };
    final days = (parts['BYDAY'] ?? '').split(',').where((d) => d.isNotEmpty);
    final first = start == null ? null : _date(start);

    if (parts['FREQ'] == 'MONTHLY' && days.length == 1) {
      final match = RegExp(r'^(-?\d)([A-Z]{2})$').firstMatch(days.first);
      final weekday = _byDayCodes.indexOf(match?.group(2) ?? '') + 1;
      final ordinal = int.tryParse(match?.group(1) ?? '');
      if (weekday > 0 && monthlyOrdinals.contains(ordinal)) {
        return RuleSchedule(
          summary: summary,
          repeat: RuleRepeat.monthly,
          start: first,
          end: until,
          ordinal: ordinal!,
          weekday: weekday,
        );
      }
    }
    return RuleSchedule(
      summary: summary,
      start: first,
      end: until,
      weekdays: {
        for (final day in days)
          if (_byDayCodes.indexOf(day) case final index when index >= 0)
            index + 1,
      },
    );
  }

  RuleSchedule copyWith({
    RuleRepeat? repeat,
    DateTime? Function()? start,
    DateTime? Function()? end,
    Set<int>? weekdays,
    int? ordinal,
    int? weekday,
  }) => RuleSchedule(
    repeat: repeat ?? this.repeat,
    start: start == null ? this.start : start(),
    end: end == null ? this.end : end(),
    weekdays: weekdays ?? this.weekdays,
    ordinal: ordinal ?? this.ordinal,
    weekday: weekday ?? this.weekday,
    summary: summary,
  );

  /// 名前を替える。空なら名前を外す
  RuleSchedule withSummary(String summary) => RuleSchedule(
    repeat: repeat,
    start: start,
    end: end,
    weekdays: weekdays,
    ordinal: ordinal,
    weekday: weekday,
    summary: summary.trim().isEmpty ? null : summary.trim(),
  );

  /// 保存に要るものがそろっているか
  bool get isComplete => switch (repeat) {
    RuleRepeat.weekly => weekdays.isNotEmpty,
    RuleRepeat.monthly => true,
    RuleRepeat.none => start != null && end != null && !end!.isBefore(start!),
  };

  /// [date] が繰り返しの回に当たるか
  bool _occursOn(DateTime date) => switch (repeat) {
    RuleRepeat.weekly => weekdays.contains(date.weekday),
    RuleRepeat.monthly =>
      date.weekday == weekday &&
          (ordinal == -1
              ? _addDays(date, 7).month != date.month
              : (date.day - 1) ~/ 7 + 1 == ordinal),
    RuleRepeat.none => true,
  };

  /// 繰り返すとき、始まりの日以降で最初の回。終わりの日までに無ければ null
  DateTime? get firstOccurrence {
    final start = this.start;
    if (start == null) return null;
    // 毎月の第何曜日も、1年あれば必ず当たる
    for (var i = 0; i < 400; i++) {
      final date = _addDays(start, i);
      if (end case final end? when date.isAfter(end)) return null;
      if (_occursOn(date)) return date;
    }
    return null;
  }

  /// 始まりから終わりまでに1回も当たらない。保存しても意味がないので止める
  bool get hasNoOccurrence =>
      repeat != RuleRepeat.none &&
      isComplete &&
      start != null &&
      firstOccurrence == null;

  String? get _recurrence {
    final byDay = switch (repeat) {
      RuleRepeat.weekly => [
        for (var day = 1; day <= 7; day++)
          if (weekdays.contains(day)) _byDayCodes[day - 1],
      ].join(','),
      RuleRepeat.monthly => '$ordinal${_byDayCodes[weekday - 1]}',
      RuleRepeat.none => null,
    };
    if (byDay == null) return null;
    final until = end == null ? '' : ';UNTIL=${_compact(end!)}';
    return 'RRULE:FREQ=${repeat == RuleRepeat.weekly ? 'WEEKLY' : 'MONTHLY'}'
        ';BYDAY=$byDay$until';
  }

  /// API に送る形。[isComplete] で、[hasNoOccurrence] でないときだけ呼ぶ
  DaydutyRuleInput toApi({required String? member}) {
    // RFC 5545 では、繰り返しの DTSTART は最初の回にする
    final first = repeat == RuleRepeat.none ? start : firstOccurrence;
    final last = repeat == RuleRepeat.none ? end : first;
    return DaydutyRuleInput(
      member: member,
      summary: summary,
      start: first == null ? null : DaydutyRuleInput$Start(date: first),
      end: last == null ? null : DaydutyRuleInput$End(date: _addDays(last, 1)),
      recurrence: _recurrence,
    );
  }

  /// 一覧に出す繰り返し。「毎週 月曜日、水曜日」「毎月 第3水曜日」。繰り返さなければ null
  String? get recurrenceLabel => switch (repeat) {
    RuleRepeat.weekly =>
      '毎週 ${[for (var day = 1; day <= 7; day++)
        if (weekdays.contains(day)) '${weekdayNames[day - 1]}曜日'].join('、')}',
    RuleRepeat.monthly =>
      '毎月 ${ordinalLabel(ordinal)}${weekdayNames[weekday - 1]}曜日',
    RuleRepeat.none => null,
  };

  /// 一覧に出す期間。「2026年12月21日 – 12月25日」。始まりにだけ必ず年を書く。どちらも無ければ null
  String? get periodLabel {
    String full(DateTime d) => '${d.year}年${d.month}月${d.day}日';
    final start = this.start;
    final end = this.end;
    return switch ((start, end)) {
      (null, null) => null,
      (final s?, final e?) when s == e => full(s),
      (final s?, final e?) =>
        '${full(s)} – ${s.year == e.year ? '${e.month}月${e.day}日' : full(e)}',
      (final s?, null) => '${full(s)} –',
      (null, final e?) => '– ${full(e)}',
    };
  }

  /// 確認の文などに出す、何の日か。繰り返しか、繰り返さなければ期間
  String get label => recurrenceLabel ?? periodLabel ?? '';
}
