import 'package:nocsis/generated/api_client/api.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'slack_provider.g.dart';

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

/// メンバーの画面に出す、連携しているワークスペースの人。連携していないときと、まだ分からないときは null。
/// 一覧を読めなかったときは、連携していないとは限らないので、一覧を読めないトークンと同じく ID だけで扱う
@riverpod
SlackMembers? connectedSlackMembers(Ref ref, String groupId) {
  final slackMembers = ref.watch(slackMembersProvider(groupId));
  // 結びつけは表のセルが読むが、セルはメンバーの一覧が返ってから描かれる。
  // 連携を確かめ始めた時点で読み始め、メンバーと Slack の一覧と並べて取る
  ref.listen(slackLinksProvider(groupId), (_, _) {});
  if (slackMembers.hasValue) return slackMembers.value;
  if (slackMembers.hasError) {
    return const SlackMembers(listable: false, items: []);
  }
  return null;
}
