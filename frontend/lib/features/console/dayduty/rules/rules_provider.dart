import 'package:nocsis/features/console/dayduty/schedule_provider.dart';
import 'package:nocsis/generated/api_client/api.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'rules_provider.g.dart';

/// 日直の決まりの一覧。日直のない日が先で、続く除外日は出席番号の順
@riverpod
class DaydutyRuleList extends _$DaydutyRuleList {
  @override
  Future<List<DaydutyRule>> build(String groupId) async {
    final client = await ref.watch(apiClientProvider.future);
    final response = await client.apiV1GroupsGroupIdDaydutyRulesGet(
      groupId: groupId,
    );

    if (response.isSuccessful && response.body != null) {
      return response.body!.items;
    }
    throw Exception('Dayduty rules fetch failed: ${response.statusCode}');
  }

  /// 保存した返事の [saved] を、同じ ID の決まりと差し替える
  void replace(DaydutyRule saved) {
    // 読んでいる途中の一覧は、保存の前の中身かもしれない
    final reading = state.isLoading;
    if (state.value case final rules?) {
      state = AsyncData([
        for (final rule in rules) rule.id == saved.id ? saved : rule,
      ]);
    }
    if (reading) ref.invalidateSelf();
  }
}

/// 決まりを変えた後に、一覧と予定を読み直す。戻った一覧に古い中身を出さないよう、一覧を読み終えるまで待つ
Future<void> refreshDaydutyRules(
  ProviderContainer container,
  String groupId,
) async {
  container.invalidate(scheduleProvider(groupId));
  container.invalidate(daydutyRuleListProvider(groupId));
  try {
    await container.read(daydutyRuleListProvider(groupId).future);
  } catch (_) {
    // 読めなければ一覧が知らせる
  }
}
