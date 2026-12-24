import 'package:nocsis/core/unexpected_failure.dart';
import 'package:nocsis/generated/api_client/api.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'slack_integration_provider.g.dart';

/// グループが Slack のボットトークンを登録しているかと、登録していれば、そのトークンを今 Slack に問い合わせた結果。
/// 読み直すたびに、backend が Slack に確かめ直す
@riverpod
Future<SlackIntegration> slackIntegration(Ref ref, String groupId) async {
  final client = await ref.watch(apiClientProvider.future);
  final response = await client.apiV1GroupsGroupIdSlackIntegrationGet(
    groupId: groupId,
  );

  if (response.isSuccessful && response.body != null) {
    return response.body!;
  }
  throw UnexpectedResponse(response);
}
