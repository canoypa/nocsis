import 'package:nocsis/core/unexpected_failure.dart';
import 'package:intl/intl.dart';
import 'package:nocsis/generated/api_client/api.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'schedule_provider.g.dart';

/// 予定の1行。ふつうは1日分で、長く続く日直のない日は全部で1行にまとまっている
typedef ScheduleRow = DaydutySchedule$Rows$Item;
typedef ScheduleDay = DaydutySchedule$Rows$Item$Days$Item;

extension ScheduleRowDates on ScheduleRow {
  bool get isMerged => days.length > 1;

  DateTime get firstDate => dateOnly(days.first.date);

  /// まとめた行の終わりの日。「〜1/7」。まとめていなければ null
  String? get untilText {
    if (!isMerged) return null;
    final last = days.last.date;
    return openEnded ? '〜' : '〜${last.month}/${last.day}';
  }
}

/// 予定に出す日数。1行にまとめた日直のない日は数えない
const scheduleDays = 14;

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
  for (var i = 0; i < scheduleDays; i++)
    DateTime(start.year, start.month, start.day + i),
];

/// 今日から [scheduleDays] 日分の予定
@riverpod
Future<List<ScheduleRow>> schedule(Ref ref, String groupId) async {
  final client = await ref.watch(apiClientProvider.future);
  final response = await client.apiV1GroupsGroupIdDaydutyScheduleGet(
    groupId: groupId,
    count: scheduleDays,
  );

  if (response.isSuccessful && response.body != null) {
    return response.body!.rows;
  }
  throw UnexpectedResponse(response);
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
ScheduleDay? dayOf(List<ScheduleRow> rows, DateTime date) {
  for (final day in rows.expand((row) => row.days)) {
    if (dateOnly(day.date) == date) return day;
  }
  return null;
}
