import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/slack_avatar.dart';
import 'package:nocsis/core/slack_account.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/providers/slack.dart';

/// 表の見出し、欄の名前、CSV の列の見出しに使う、Slack アカウントの呼び名
const slackAccountLabel = 'Slack アカウント';

/// 生徒に設定した Slack アカウント。Slack での見え方 (アイコンと @表示名) で出す。
/// 一覧を読めないときや、もう一覧にいない人は ID だけ。設定していなければ何も出さない
class SlackAccountCell extends ConsumerWidget {
  final String groupId;
  final Member member;

  const SlackAccountCell({
    super.key,
    required this.groupId,
    required this.member,
  });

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
      child: SlackAvatarAndName(
        slackUserId: slackUserId,
        slackMember: slackMember,
      ),
    );
  }
}

/// Slack での見え方 (アイコンと @表示名)。一覧にいなければ ID だけ
class SlackAvatarAndName extends StatelessWidget {
  final String slackUserId;
  final SlackMember? slackMember;

  const SlackAvatarAndName({
    super.key,
    required this.slackUserId,
    required this.slackMember,
  });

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
