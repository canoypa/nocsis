import 'package:nocsis/core/unexpected_failure.dart';
import 'package:nocsis/generated/api_client/api.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'group_calendars_provider.g.dart';

/// グループが読む授業とイベントのカレンダーと、それぞれを今読めるか。
/// 読み直すたびに、backend が Google カレンダーを読めるかを確かめ直す
@riverpod
Future<GroupCalendars> groupCalendars(Ref ref, String groupId) async {
  final client = await ref.watch(apiClientProvider.future);
  final response = await client.apiV1GroupsGroupIdCalendarsGet(
    groupId: groupId,
  );

  if (response.isSuccessful && response.body != null) {
    return response.body!;
  }
  throw UnexpectedResponse(response);
}
