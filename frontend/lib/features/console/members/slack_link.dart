import 'package:nocsis/core/unexpected_failure.dart';
import 'package:nocsis/generated/api_client/api.swagger.dart';
import 'package:nocsis/features/console/members/slack_account.dart';

/// メンバー (生徒と先生) の ID ごとの名前。Slack アカウントを誰に設定済みかを言うのに使う
Map<String, String> memberNames(List<Member> members, List<Teacher> teachers) =>
    {
      for (final m in members) m.id: m.name,
      for (final t in teachers) t.id: t.name,
    };

/// 設定済みの Slack アカウントと、それを設定したメンバーの名前。[names] はメンバーの ID ごとの名前。
/// メンバーから消した人の結びつけは、サーバーでも消えているので含めない
Map<String, String> slackLinkOwners(
  Map<String, String> names,
  List<SlackLink> links, {
  String? except,
}) {
  return {
    for (final link in links)
      if (link.memberId != except) link.slackUserId: ?names[link.memberId],
  };
}

/// メンバー (生徒か先生) に Slack アカウントを設定する。null なら外す。成功したかを返す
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
    return succeededOrReport(response, expected: {409});
  } catch (error, stack) {
    reportUnexpected(error, stack);
    return false;
  }
}

/// CSV の Slack アカウントの列の、1行の値を確かめた結果。
/// 使えるときは [slackUserId] にアカウント、使えないときは [problem] に理由。値が空ならどちらも null
typedef SlackImport = ({String? slackUserId, String? problem});

/// CSV の Slack アカウントの列の値を、上の行から順に確かめる。値はメンバー ID か @表示名で受け付ける。
/// 先生が普段目にするのは @表示名なので、ワークスペースの人から探して ID にする。
/// [takenBy] は、ほかのメンバーに設定済みのアカウントと、その人の名前
List<SlackImport> checkSlackImports(
  List<String> values,
  SlackMembers slackMembers,
  Map<String, String> takenBy,
) {
  final resolved = [for (final value in values) _resolve(slackMembers, value)];

  SlackImport check(int index) {
    final value = values[index];
    final slackUserId = resolved[index].slackUserId;
    if (slackUserId == null) return resolved[index];
    if (takenBy[slackUserId] case final owner?) {
      return (slackUserId: null, problem: '「$value」は$ownerさんに設定済みです。');
    }
    // どちらを直すかは先生が決めるので、同じ人の行をすべて挙げる
    if (resolved.where((r) => r.slackUserId == slackUserId).length > 1) {
      return (slackUserId: null, problem: '「$value」が重複しています。');
    }
    return resolved[index];
  }

  return [for (var index = 0; index < values.length; index++) check(index)];
}

/// CSV の1つの値を、ワークスペースの人から探す
SlackImport _resolve(SlackMembers slackMembers, String value) {
  if (value.isEmpty) return (slackUserId: null, problem: null);
  return switch (resolveSlackAccount(
    slackMembers.items,
    value,
    withoutAt: true,
  )) {
    SlackAccountFound(:final slackUserId) => (
      slackUserId: slackUserId,
      problem: null,
    ),
    SlackAccountAmbiguous() => (
      slackUserId: null,
      problem: '「$value」に当たる人が複数います。',
    ),
    // 一覧を読めないトークンでは、名前から探せない
    SlackAccountNotFound() when !slackMembers.listable => (
      slackUserId: null,
      problem: '「$value」は名前で探せません。メンバー ID で書いてください。',
    ),
    SlackAccountNotFound() => (slackUserId: null, problem: '「$value」が見つかりません。'),
  };
}
