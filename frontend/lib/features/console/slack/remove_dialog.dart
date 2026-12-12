import 'package:nocsis/core/unexpected_failure.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/basic_dialog.dart';
import 'package:nocsis/core/dialog.dart';
import 'package:nocsis/features/console/members/slack_provider.dart';
import 'package:nocsis/features/console/slack/slack_integration_provider.dart';
import 'package:nocsis/features/console/slack/slack_notification_results_provider.dart';
import 'package:nocsis/providers/api_client.dart';

/// 登録の解除。通知が止まり、ワークスペースの中の ID を指す設定も消えるので、押す前に確かめる
class RemoveSlackIntegrationDialog extends StatefulWidget {
  final String groupId;

  const RemoveSlackIntegrationDialog({super.key, required this.groupId});

  @override
  State<RemoveSlackIntegrationDialog> createState() =>
      _RemoveSlackIntegrationDialogState();
}

class _RemoveSlackIntegrationDialogState
    extends State<RemoveSlackIntegrationDialog> {
  bool _submitting = false;
  bool _failed = false;

  Future<void> _submit() async {
    setState(() {
      _submitting = true;
      _failed = false;
    });
    final groupId = widget.groupId;
    final container = ProviderScope.containerOf(context, listen: false);
    final succeeded = await runDialogOperation(context, () async {
      try {
        final client = await container.read(apiClientProvider.future);
        final response = await client.apiV1GroupsGroupIdSlackIntegrationDelete(
          groupId: groupId,
        );
        return succeededOrReport(response);
      } catch (error, stack) {
        reportUnexpected(error, stack);
        return false;
      }
    });
    container
      ..invalidate(slackIntegrationProvider(groupId))
      ..invalidate(slackMembersProvider(groupId))
      ..invalidate(slackLinksProvider(groupId))
      ..invalidate(slackNotificationResultsProvider(groupId));
    if (!mounted) return;
    if (succeeded) {
      closeDialog(context);
      return;
    }
    setState(() {
      _submitting = false;
      _failed = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    return BasicDialog(
      title: 'Slack app の登録を解除しますか？',
      content: const Text(
        '日直とイベントの通知が止まり、送り先のチャンネルとメンバーの Slack アカウントの連携も解除されます。',
      ),
      problem: _failed,
      actions: [
        const BasicDialogCancelButton(),
        TextButton(
          onPressed: _submitting ? null : _submit,
          child: const Text('解除する'),
        ),
      ],
    );
  }
}
