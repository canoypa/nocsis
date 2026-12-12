import 'package:nocsis/generated/api_client/api.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'slack_notification_results_provider.g.dart';

/// 日直とイベントの通知を、最後に送った結果。まだ送っていない通知は無い
@riverpod
Future<SlackNotificationResults> slackNotificationResults(
  Ref ref,
  String groupId,
) async {
  final client = await ref.watch(apiClientProvider.future);
  final response = await client.apiV1GroupsGroupIdSlackNotificationResultsGet(
    groupId: groupId,
  );

  if (response.isSuccessful && response.body != null) {
    return response.body!;
  }
  throw Exception(
    'Slack notification results fetch failed: ${response.statusCode}',
  );
}
