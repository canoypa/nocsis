import 'package:nocsis/generated/api_client/api.swagger.dart';
import 'package:nocsis/features/console/members/slack_account.dart';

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

/// CSV の Slack アカウントの列の、1行の値を確かめた結果。
/// 使えるときは [slackUserId] にアカウント、使えないときは [problem] に理由。値が空ならどちらも null
typedef SlackImport = ({String? slackUserId, String? problem});

/// CSV の Slack アカウントの列の値を、上の行から順に確かめる。値はメンバー ID か @表示名で受け付ける。
/// 先生が普段目にするのは @表示名なので、ワークスペースの人から探して ID にする。
/// [takenBy] は、ほかの生徒に設定済みのアカウントと、その生徒の名前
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
