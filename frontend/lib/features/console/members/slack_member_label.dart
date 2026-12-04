import 'package:material_ui/material_ui.dart';
import 'package:nocsis/features/console/members/slack_avatar.dart';
import 'package:nocsis/features/console/members/slack_account.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';

/// Slack での見え方 (アイコンと @表示名)。一覧にいなければ ID だけ
class SlackMemberLabel extends StatelessWidget {
  final String slackUserId;
  final SlackMember? slackMember;

  const SlackMemberLabel({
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
