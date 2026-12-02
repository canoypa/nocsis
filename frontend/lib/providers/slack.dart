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

/// Slack のメンバー ID の形。ワークスペースの人は U、Enterprise Grid の人は W で始まる
bool isSlackUserId(String value) =>
    RegExp(r'^[UW][A-Z0-9]{1,31}$').hasMatch(value);

/// Slack がメンションに出すとおりの名前。名前が無ければメンバー ID
String slackHandle(SlackMember member) =>
    member.displayName.isEmpty ? member.slackUserId : '@${member.displayName}';

/// 設定済みの Slack アカウントと、それを設定した生徒の名前。
/// 名簿から消した生徒の結びつけは、サーバーでも消えているので含めない
Map<String, String> slackLinkOwners(
  List<Member> members,
  List<SlackLink> links, {
  String? except,
}) {
  final names = {for (final m in members) m.id: m.name};
  return {
    for (final link in links)
      if (link.memberId != except) link.slackUserId: ?names[link.memberId],
  };
}

/// 生徒に Slack アカウントを設定する。null なら外す。成功したかを返す
Future<bool> saveSlackLink(
  Api client, {
  required String groupId,
  required String memberId,
  required String? slackUserId,
}) async {
  try {
    final response = slackUserId == null
        ? await client.apiV1GroupsGroupIdSlackLinksMemberIdDelete(
            groupId: groupId,
            memberId: memberId,
          )
        : await client.apiV1GroupsGroupIdSlackLinksMemberIdPut(
            groupId: groupId,
            memberId: memberId,
            body: SlackLinkPutJson(slackUserId: slackUserId),
          );
    return response.isSuccessful;
  } catch (_) {
    return false;
  }
}
