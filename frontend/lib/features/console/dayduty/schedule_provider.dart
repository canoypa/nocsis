import 'package:nocsis/core/unexpected_failure.dart';
import 'package:intl/intl.dart';
import 'package:nocsis/generated/api_client/api.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'schedule_provider.g.dart';

/// 予定に出す日数。1行にまとめた日直のない日は数えない
const scheduleDays = 14;

/// 日直のない日がこの日数以上続けば、予定の1行にまとめる
const _mergedDays = 7;

/// 読み込む日数。[scheduleDays] 日分に足りなければ、次の日数で読み直す。長く読むほど backend の計算が
/// 増えるので、ふだんは [scheduleDays] 日目から始まる長い休みに気づける分だけ読む。最後は API が
/// 一度に返せる上限
const _loadedDays = [scheduleDays + _mergedDays - 1, 60, 100];

/// 予定の最初の日。日直を決める日本の今日
@riverpod
DateTime scheduleStart(Ref ref) {
  // 端末の時間帯で数えると、海外の端末で今日がずれる。日本は夏時間がないので
  // 時間帯のライブラリを入れずに +9 時間で足りる
  final now = DateTime.now().toUtc().add(const Duration(hours: 9));
  return DateTime(now.year, now.month, now.day);
}

/// 読み込む前に出しておく日付
List<DateTime> scheduleDates(DateTime start) => [
  for (var i = 0; i < scheduleDays; i++) _daysAfter(start, i),
];

DateTime _daysAfter(DateTime date, int days) =>
    DateTime(date.year, date.month, date.day + days);

/// 予定の1行。ふつうは1日分で、長く続く日直のない日は全部で1行にする
class ScheduleRow {
  final List<DaydutyDays$Days$Item> days;

  /// 読み込んだ範囲の終わりまで日直のない日が続いていて、いつ終わるか分からない
  final bool isEndUnknown;

  const ScheduleRow(this.days, {this.isEndUnknown = false});

  bool get isMerged => days.length > 1;

  DateTime get firstDate => dateOnly(days.first.date);

  /// まとめた行の終わりの日。「〜1/7」。まとめていなければ null
  String? get untilText {
    if (!isMerged) return null;
    final last = days.last.date;
    return isEndUnknown ? '〜' : '〜${last.month}/${last.day}';
  }
}

/// [days] を [scheduleDays] 日分の行にする。[days] が足りなければ、ある分だけ返す
List<ScheduleRow> scheduleRows(List<DaydutyDays$Days$Item> days) {
  final rows = <ScheduleRow>[];
  var shown = 0;
  var i = 0;
  while (i < days.length && shown < scheduleDays) {
    final noDuty = days.skip(i).takeWhile((d) => d.members.isEmpty).toList();
    if (noDuty.length >= _mergedDays) {
      i += noDuty.length;
      rows.add(ScheduleRow(noDuty, isEndUnknown: i == days.length));
    } else {
      rows.add(ScheduleRow([days[i]]));
      shown++;
      i++;
    }
  }
  return rows;
}

/// 今日からの日直。[scheduleDays] 日分の行を作れるだけ読む
@riverpod
Future<List<DaydutyDays$Days$Item>> schedule(Ref ref, String groupId) async {
  final start = ref.watch(scheduleStartProvider);
  final client = await ref.watch(apiClientProvider.future);
  var days = <DaydutyDays$Days$Item>[];
  for (final count in _loadedDays) {
    final response = await client.apiV1GroupsGroupIdDaydutyDaysGet(
      groupId: groupId,
      from: scheduleDateParam(start),
      to: scheduleDateParam(_daysAfter(start, count - 1)),
    );
    if (!response.isSuccessful || response.body == null) {
      throw UnexpectedResponse(response);
    }
    days = response.body!.days;
    final single = scheduleRows(days).where((row) => !row.isMerged);
    if (single.length >= scheduleDays) break;
  }
  return days;
}

/// URL に入れる日付 (YYYY-MM-DD)
String scheduleDateParam(DateTime date) =>
    DateFormat('yyyy-MM-dd').format(date);

/// URL の日付を読む。読めなければ null
DateTime? parseScheduleDateParam(String value) {
  final date = DateTime.tryParse(value);
  return date == null || scheduleDateParam(date) != value
      ? null
      : dateOnly(date);
}

/// 日付だけにする。API の日付と予定の日付を突き合わせる
DateTime dateOnly(DateTime date) => DateTime(date.year, date.month, date.day);

const _weekdays = ['月', '火', '水', '木', '金', '土', '日'];

/// 「12月14日」
String monthDay(DateTime date) => '${date.month}月${date.day}日';

/// 「12月14日（月）」。区切りの括弧は全角で、前後に空けない
String monthDayWeekday(DateTime date) =>
    '${monthDay(date)}（${_weekdays[date.weekday - 1]}）';

/// 1日分の日直を、その日の日付で探す。予定に無ければ null
DaydutyDays$Days$Item? dayOf(List<DaydutyDays$Days$Item> days, DateTime date) {
  for (final day in days) {
    if (dateOnly(day.date) == date) return day;
  }
  return null;
}
