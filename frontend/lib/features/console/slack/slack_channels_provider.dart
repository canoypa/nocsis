import 'package:nocsis/core/unexpected_failure.dart';
import 'package:nocsis/generated/api_client/api.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'slack_channels_provider.g.dart';

/// 連携しているワークスペースの公開チャンネル。channels:read が無ければ listable が false
@riverpod
Future<SlackChannels> slackChannels(Ref ref, String groupId) async {
  final client = await ref.watch(apiClientProvider.future);
  final response = await client.apiV1GroupsGroupIdSlackChannelsGet(
    groupId: groupId,
  );

  if (response.isSuccessful && response.body != null) {
    return response.body!;
  }
  throw UnexpectedResponse(response);
}
