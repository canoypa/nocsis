import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/core/member_link.dart';
import 'package:nocsis/components/slack_account_field.dart';
import 'package:nocsis/components/slack_account.dart';
import 'package:nocsis/core/slack_account.dart';
import 'package:nocsis/core/slack_link.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/members.dart';
import 'package:nocsis/providers/slack.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'slack_member_link.g.dart';

/// メンバーの画面に差し込む Slack アカウント。連携していないグループには出さない (null)
@riverpod
MemberLink? slackMemberLink(Ref ref, String groupId) {
  final slackMembers = ref.watch(slackMembersProvider(groupId));
  // 結びつけはセルが読むが、セルはメンバーの一覧が返ってから描かれる。
  // 画面を開いた時点で読み始め、メンバーと Slack の一覧と並べて取る
  ref.listen(slackLinksProvider(groupId), (_, _) {});
  // 連携しているかは、一覧を読めて初めて分かる。
  // 読めなかったときは連携していないとは限らないので、一覧を読めないトークンと同じく ID だけで扱う
  final SlackMembers members;
  if (slackMembers.hasValue) {
    final value = slackMembers.value;
    if (value == null) return null;
    members = value;
  } else if (slackMembers.hasError) {
    members = const SlackMembers(listable: false, items: []);
  } else {
    return null;
  }
  // 表の値は、設定済みの人と見比べる。見比べられるまでは差し込まない。
  // 読み終えたら確かめ直せるよう、見張っておく
  final groupMembers = ref.watch(membersProvider(groupId)).value;
  final links = ref.watch(slackLinksProvider(groupId)).value;
  if (groupMembers == null || links == null) return null;
  final takenBy = slackLinkOwners(groupMembers, links);
  // 保存のたびに結びつけを読み直すので、この provider も作り直される。
  // 保存は作り直した後にも続くので、ref でなく container を使う
  final container = ref.container;

  /// CSV の値を、行ごとに確かめる。値はメンバー ID か、@表示名で受け付ける。
  /// 先生が普段目にするのは @表示名なので、ワークスペースのメンバーから探して ID にする
  List<MemberLinkImport> import(List<String> values) {
    final resolved = [for (final value in values) _resolve(members, value)];
    final ids = [for (final r in resolved) r.id];
    return [
      for (final (index, value) in values.indexed)
        _importOf(
          value,
          problem: switch (resolved[index]) {
            (id: _, problem: final problem?) => problem,
            (id: final id?, problem: _) when takenBy.containsKey(id) =>
              '「$value」は${takenBy[id]}さんに設定済みです。',
            // どちらを直すかは先生が決めるので、同じ人の行をすべて挙げる
            (id: final id?, problem: _)
                when ids.where((other) => other == id).length > 1 =>
              '「$value」が重複しています。',
            _ => null,
          },
          slackMember: members.items
              .where((m) => m.slackUserId == resolved[index].id)
              .firstOrNull,
          slackUserId: resolved[index].id,
          save: (memberId) async {
            final succeeded = await saveSlackLink(
              await container.read(apiClientProvider.future),
              groupId: groupId,
              memberId: memberId,
              slackUserId: resolved[index].id!,
            );
            container.invalidate(slackLinksProvider(groupId));
            return succeeded;
          },
        ),
    ];
  }

  return MemberLink(
    heading: 'Slack アカウント',
    cell: (context, member) =>
        SlackAccountCell(groupId: groupId, member: member),
    field: (context, member, onChanged) => SlackAccountField(
      groupId: groupId,
      member: member,
      onChanged: onChanged,
    ),
    import: import,
  );
}

/// CSV の1つの値を、メンバー ID にする。空なら ID も問題も null
({String? id, String? problem}) _resolve(SlackMembers members, String value) {
  if (value.isEmpty) return (id: null, problem: null);
  return switch (resolveSlackAccount(members.items, value, withoutAt: true)) {
    SlackAccountFound(:final slackUserId) => (id: slackUserId, problem: null),
    SlackAccountAmbiguous() => (id: null, problem: '「$value」に当たる人が複数います。'),
    // 一覧を読めないトークンでは、名前から探せない
    SlackAccountNotFound() when !members.listable => (
      id: null,
      problem: '「$value」は名前で探せません。メンバー ID で書いてください。',
    ),
    SlackAccountNotFound() => (id: null, problem: '「$value」が見つかりません。'),
  };
}

MemberLinkImport _importOf(
  String value, {
  required String? problem,
  required SlackMember? slackMember,
  required String? slackUserId,
  required Future<bool> Function(String memberId) save,
}) {
  if (value.isEmpty) {
    return const MemberLinkImport(edit: MemberLinkEdit(valid: true));
  }
  if (problem != null) {
    return MemberLinkImport(
      problem: problem,
      edit: const MemberLinkEdit(valid: false),
    );
  }
  return MemberLinkImport(
    preview: SlackAccount(slackUserId: slackUserId!, slackMember: slackMember),
    edit: MemberLinkEdit(valid: true, save: save),
  );
}
