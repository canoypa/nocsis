import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/components/member_link.dart';
import 'package:nocsis/components/slack_account_field.dart';
import 'package:nocsis/components/slack_avatar.dart';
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
  if (slackMembers.hasValue && slackMembers.value == null) return null;
  if (!slackMembers.hasValue && !slackMembers.hasError) return null;

  return MemberLink(
    heading: 'Slack アカウント',
    cell: (context, member) =>
        _SlackAccountCell(groupId: groupId, member: member),
    field: (context, member, onChanged) => SlackAccountField(
      groupId: groupId,
      member: member,
      onChanged: onChanged,
    ),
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
