import 'package:nocsis/generated/api_client/api.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'slack.g.dart';

/// グループが連携している Slack のワークスペースの全員。連携していなければ null。
/// メンバーを読む権限が無ければ、listable が false で空
@riverpod
Future<SlackMembers?> slackMembers(Ref ref, String groupId) async {
  final client = await ref.watch(apiClientProvider.future);
  final response = await client.apiV1GroupsGroupIdSlackMembersGet(
    groupId: groupId,
  );

  if (response.statusCode == 409) return null;
  if (response.isSuccessful && response.body != null) {
    return response.body;
  }
  throw Exception('Slack members fetch failed: ${response.statusCode}');
}

/// 名簿の生徒と Slack の人との結びつけ
@riverpod
Future<List<SlackLink>> slackLinks(Ref ref, String groupId) async {
  final client = await ref.watch(apiClientProvider.future);
  final response = await client.apiV1GroupsGroupIdSlackLinksGet(
    groupId: groupId,
  );

  if (response.isSuccessful && response.body != null) {
    return response.body!.items;
  }
  throw Exception('Slack links fetch failed: ${response.statusCode}');
}

/// Slack がメンションに出すとおりの名前。名前が無ければメンバー ID
String slackHandle(SlackMember member) =>
    member.displayName.isEmpty ? member.slackUserId : '@${member.displayName}';
