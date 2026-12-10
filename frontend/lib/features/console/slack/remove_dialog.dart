import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/basic_dialog.dart';
import 'package:nocsis/core/dialog.dart';
import 'package:nocsis/features/console/members/slack_provider.dart';
import 'package:nocsis/features/console/slack/slack_integration_provider.dart';
import 'package:nocsis/providers/api_client.dart';

/// 登録の解除。通知が止まり、ワークスペースの中の ID を指す設定も消えるので、押す前に確かめる
class RemoveSlackIntegrationDialog extends StatelessWidget {
  final String groupId;

  const RemoveSlackIntegrationDialog({super.key, required this.groupId});

  @override
  Widget build(BuildContext context) {
    return BasicDialog(
      title: 'Slack app の登録を解除しますか？',
      content: const Text(
        '日直とイベントの通知が止まり、送り先のチャンネルとメンバーの Slack アカウントの連携も解除されます。',
      ),
      actions: [
        const BasicDialogCancelButton(),
        TextButton(
          onPressed: () {
            _remove(context, groupId);
            closeDialog(context);
          },
          child: const Text('解除する'),
        ),
      ],
    );
  }
}

Future<void> _remove(BuildContext context, String groupId) async {
  // 応答を待つあいだにダイアログが閉じるので、context は最初に読むだけにする
  final container = ProviderScope.containerOf(context, listen: false);
  final messenger = ScaffoldMessenger.of(context);
  const failure = SnackBar(content: Text('登録を解除できませんでした。'));

  try {
    final client = await container.read(apiClientProvider.future);
    final response = await client.apiV1GroupsGroupIdSlackIntegrationDelete(
      groupId: groupId,
    );
    if (!response.isSuccessful) messenger.showSnackBar(failure);
  } catch (_) {
    messenger.showSnackBar(failure);
  }
  container
    ..invalidate(slackIntegrationProvider(groupId))
    ..invalidate(slackMembersProvider(groupId))
    ..invalidate(slackLinksProvider(groupId));
}
