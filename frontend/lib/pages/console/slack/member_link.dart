import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/pages/console/members/link_column.dart';
import 'package:nocsis/pages/console/slack/account_field.dart';
import 'package:nocsis/pages/console/slack/avatar.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/members.dart';
import 'package:nocsis/providers/slack.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'member_link.g.dart';

/// メンバーの画面に差し込む Slack アカウント。連携していないグループには出さない (null)
@riverpod
MemberLink? slackMemberLink(Ref ref, String groupId) {
  final members = ref.watch(slackMembersProvider(groupId)).value;
  if (members == null) return null;
  // 名簿の値は、設定済みの人と見比べる。読み終えたら確かめ直せるよう、見張っておく
  final takenBy = slackLinkOwners(
    ref.watch(membersProvider(groupId)).value ?? const [],
    ref.watch(slackLinksProvider(groupId)).value ?? const [],
  );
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
        _SlackAccountCell(groupId: groupId, member: member),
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
  if (isSlackUserId(value)) return (id: value, problem: null);
  final handle = value.startsWith('@') ? value : '@$value';
  final found = [
    for (final member in members.items)
      if (slackHandle(member) == handle) member.slackUserId,
  ];
  return switch (found) {
    [] => (id: null, problem: '「$value」が見つかりません。'),
    [final id] => (id: id, problem: null),
    _ => (id: null, problem: '「$value」に当たる人が複数います。'),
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
    preview: _SlackAccount(slackUserId: slackUserId!, slackMember: slackMember),
    edit: MemberLinkEdit(valid: true, save: save),
  );
}

/// 生徒に設定した Slack アカウント。Slack での見え方 (アイコンと @表示名) で出す。
/// 一覧を読めないときや、もう一覧にいない人は ID だけ。設定していなければ何も出さない
class _SlackAccountCell extends ConsumerWidget {
  final String groupId;
  final Member member;

  const _SlackAccountCell({required this.groupId, required this.member});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final slackUserId = ref
        .watch(slackLinksProvider(groupId))
        .value
        ?.where((link) => link.memberId == member.id)
        .firstOrNull
        ?.slackUserId;
    if (slackUserId == null) return const SizedBox.shrink();
    final slackMember = ref
        .watch(slackMembersProvider(groupId))
        .value
        ?.items
        .where((m) => m.slackUserId == slackUserId)
        .firstOrNull;

    return DefaultTextStyle.merge(
      style: Theme.of(context).textTheme.bodyLarge,
      child: _SlackAccount(slackUserId: slackUserId, slackMember: slackMember),
    );
  }
}

/// Slack での見え方 (アイコンと @表示名)。一覧にいなければ ID だけ
class _SlackAccount extends StatelessWidget {
  final String slackUserId;
  final SlackMember? slackMember;

  const _SlackAccount({required this.slackUserId, required this.slackMember});

  @override
  Widget build(BuildContext context) {
    final slackMember = this.slackMember;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 8,
      children: [
        SlackAvatar(image: slackMember?.image, size: 24),
        Flexible(
          child: Text(
            slackMember == null ? slackUserId : slackHandle(slackMember),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}
