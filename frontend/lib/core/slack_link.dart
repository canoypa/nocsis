import 'package:nocsis/generated/api_client/api.swagger.dart';

/// 設定済みの Slack アカウントと、それを設定した生徒の名前。
/// メンバーから消した生徒の結びつけは、サーバーでも消えているので含めない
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
