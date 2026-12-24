import 'package:chopper/chopper.dart' as chopper;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/core/unexpected_failure.dart';
import 'package:nocsis/features/console/dayduty/rules/rules_provider.dart';
import 'package:nocsis/features/console/dayduty/schedule_provider.dart';
import 'package:nocsis/features/console/dayduty/undo_problem_provider.dart';
import 'package:nocsis/generated/api_client/api.swagger.dart';
import 'package:nocsis/providers/api_client.dart';

/// 日直の変更の送り方。送った結果を返す
typedef DaydutySend<T> = Future<chopper.Response<T>> Function(Api client);

/// 日直の変更を送り、成功すれば予定 (と決まり) を読み直してから返事を返す。失敗なら null。
/// 読み直せなくても変更は済んでいるので、成功として返す。予定の場所が読めなかったことを出す
///
/// 失敗しても読み直す。409 は、開いた後にほかの人が日直を変えたときに返る。返事が途切れたときは、変更が済んでいる
/// ことがある。どちらも古い日直のままだと、同じ変更を重ねて入れてしまう
Future<chopper.Response<T>?> sendDaydutyChange<T>(
  ProviderContainer container,
  String groupId,
  DaydutySend<T> send, {
  Set<int> expected = const {409},
  ValueChanged<int>? onRejected,
}) async {
  final schedule = scheduleProvider(groupId);
  void reload() => container
    ..invalidate(schedule)
    ..invalidate(daydutyRuleListProvider(groupId));
  try {
    final client = await container.read(apiClientProvider.future);
    final response = await send(client);
    if (!succeededOrReport(response, expected: expected)) {
      onRejected?.call(response.statusCode);
      reload();
      return null;
    }
    reload();
    await container.read(schedule.future).then((_) {}, onError: (_) {});
    return response;
  } catch (error, stack) {
    reportUnexpected(error, stack);
    reload();
    return null;
  }
}

/// 変更を知らせる SnackBar。[undo] があれば「取り消す」を付ける。
/// 操作つきは押すか閉じるまで残る (M3 の Snackbar) ので、取り消さずに消せるよう閉じるボタンも付ける
void showDaydutySnackBar(
  ScaffoldMessengerState messenger,
  String text, {
  VoidCallback? undo,
}) {
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(text),
        showCloseIcon: undo != null,
        action: undo == null
            ? null
            : SnackBarAction(label: '取り消す', onPressed: undo),
      ),
    );
}

/// 加えた変更 (スキップ・入れ替え・日直の追加) を取り消す
DaydutySend<Object?> deleteDaydutyRecord(String groupId, String recordId) =>
    (client) => client.apiV1GroupsGroupIdDaydutyRecordsRecordIdDelete(
      groupId: groupId,
      recordId: recordId,
    );

/// 日直をしない日の決まりを消す
DaydutySend<Object?> deleteDaydutyRule(String groupId, String ruleId) =>
    (client) => client.apiV1GroupsGroupIdDaydutyRulesRuleIdDelete(
      groupId: groupId,
      ruleId: ruleId,
    );

/// SnackBar の「取り消す」を押したときに、[send] で戻す。SnackBar は失敗を出す場所でなく、シートももう閉じているので、
/// 戻せなかったときは日直の画面の見出しの直下に知らせ、予定を読み直して今の日直を出す
VoidCallback undoWith(
  ProviderContainer container,
  String groupId,
  DaydutySend<Object?> send,
) => () async {
  final problem = daydutyUndoProblemProvider(groupId).notifier;
  container.read(problem).clear();
  final response = await sendDaydutyChange(
    container,
    groupId,
    send,
    expected: const {400, 404},
  );
  // 送っている間に日直の画面を離れると notifier は破棄されるので、読み直してから知らせる
  if (response == null) container.read(problem).show();
};
