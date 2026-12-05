import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/features/console/members/slack_account_field.dart';
import 'package:nocsis/features/console/members/slack_link.dart';
import 'package:nocsis/features/console/members/slack_provider.dart';
import 'package:nocsis/features/console/members/member_name.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/features/console/members/members_provider.dart';
import 'package:nocsis/routes/dialog_page.dart';

class AddMemberDialog extends ConsumerStatefulWidget {
  final String groupId;

  const AddMemberDialog({super.key, required this.groupId});

  @override
  ConsumerState<AddMemberDialog> createState() => _AddMemberDialogState();
}

class _AddMemberDialogState extends ConsumerState<AddMemberDialog> {
  final _name = TextEditingController();

  /// Slack と連携していなければ、欄を出さないので null
  SlackAccountChoice? _slack;

  bool _submitting = false;
  String? _error;

  bool get _canSubmit =>
      !_submitting && isValidMemberName(_name.text) && (_slack?.valid ?? true);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _submitting = true;
      _error = null;
    });
    // 保存を待つ間にダイアログを閉じても読み直せるよう、ref でなく container を使う
    final container = ProviderScope.containerOf(context, listen: false);

    Member? added;
    try {
      final client = await container.read(apiClientProvider.future);
      final response = await client.apiV1GroupsGroupIdMembersPost(
        groupId: widget.groupId,
        body: MembersCreateJson(names: [_name.text.trim()]),
      );
      if (response.isSuccessful) added = response.body?.items.firstOrNull;
    } catch (_) {
      added = null;
    }
    final succeeded = added != null;
    if (added != null) {
      container.invalidate(membersProvider(widget.groupId));
      // 生徒は加わったので、結びつけを保存できなくても閉じる。表や編集で、設定していないと分かる。
      // ここで失敗にすると、送り直して同じ生徒を2回加えてしまう
      await _saveSlack(container, added.id);
    }
    if (!mounted) return;

    if (succeeded) {
      closeDialog(context);
      return;
    }

    setState(() {
      _submitting = false;
      _error = '追加できませんでした。';
    });
  }

  /// Slack アカウントを変えていれば保存する。成功したかを返す
  Future<bool> _saveSlack(ProviderContainer container, String memberId) async {
    final slack = _slack;
    if (slack == null || !slack.changed) return true;
    final succeeded = await saveSlackLink(
      await container.read(apiClientProvider.future),
      groupId: widget.groupId,
      memberId: memberId,
      slackUserId: slack.slackUserId,
    );
    container.invalidate(slackLinksProvider(widget.groupId));
    return succeeded;
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('生徒を追加'),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            TextField(
              controller: _name,
              autofocus: true,
              maxLength: 50,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _canSubmit ? _submit() : null,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                labelText: '名前',
                errorText: _error,
              ),
            ),
            if (ref.watch(connectedSlackMembersProvider(widget.groupId)) !=
                null)
              SlackAccountField(
                groupId: widget.groupId,
                memberId: null,
                onChanged: (choice) => setState(() => _slack = choice),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => closeDialog(context),
          child: const Text('キャンセル'),
        ),
        TextButton(
          onPressed: _canSubmit ? _submit : null,
          child: const Text('追加'),
        ),
      ],
    );
  }
}
