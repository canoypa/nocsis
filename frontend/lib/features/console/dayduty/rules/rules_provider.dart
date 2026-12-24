import 'package:nocsis/features/console/dayduty/schedule_provider.dart';
import 'package:nocsis/generated/api_client/api.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'rules_provider.g.dart';

/// 生徒ごとの除外日。出席番号の順
@riverpod
Future<List<DaydutyRule>> daydutyRules(Ref ref, String groupId) async {
  final client = await ref.watch(apiClientProvider.future);
  final response = await client.apiV1GroupsGroupIdDaydutyRulesGet(
    groupId: groupId,
  );

  if (response.isSuccessful && response.body != null) {
    return response.body!.items;
  }
  throw Exception('Dayduty rules fetch failed: ${response.statusCode}');
}

/// 決まりを変えた後に、一覧と予定を読み直す。戻った一覧に古い中身を出さないよう、一覧を読み終えるまで待つ。
/// 一覧を読めたかを返す
Future<bool> refreshDaydutyRules(
  ProviderContainer container,
  String groupId,
) async {
  container.invalidate(scheduleProvider(groupId));
  container.invalidate(daydutyRulesProvider(groupId));
  try {
    await container.read(daydutyRulesProvider(groupId).future);
    return true;
  } catch (_) {
    // 読めなければ一覧が知らせる
    return false;
  }
}
