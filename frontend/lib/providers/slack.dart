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

/// メンバーと Slack の人との結びつけ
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

/// 入れた文字から決まる Slack の人
sealed class SlackAccountInput {}

/// 1人に決まった
class SlackAccountFound extends SlackAccountInput {
  final String slackUserId;
  SlackAccountFound(this.slackUserId);
}

/// 同じ表示名の人が複数いて、決まらない
class SlackAccountAmbiguous extends SlackAccountInput {}

/// 当たる人がいない
class SlackAccountNotFound extends SlackAccountInput {}

/// 入れた文字を、@表示名かメンバー ID として読む。[withoutAt] なら、先頭の @ を省いた表示名も読む。
/// 「UMEDA」のように表示名がメンバー ID の形に見えることもあるので、表示名を先に探し、
/// 誰にも当たらないときだけ ID として受け取る (一覧にない人や、一覧を読めないときの ID も通す)
SlackAccountInput resolveSlackAccount(
  List<SlackMember> members,
  String input, {
  bool withoutAt = false,
}) {
  final value = input.trim();
  final handle = withoutAt && !value.startsWith('@') ? '@$value' : value;
  final found = [
    for (final member in members)
      if (slackHandle(member) == handle || slackHandle(member) == value)
        member.slackUserId,
  ];
  return switch (found) {
    [final id] => SlackAccountFound(id),
    [_, _, ...] => SlackAccountAmbiguous(),
    [] when isSlackUserId(value) => SlackAccountFound(value),
    [] => SlackAccountNotFound(),
  };
}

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
