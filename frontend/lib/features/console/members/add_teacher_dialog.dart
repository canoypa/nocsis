import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/features/console/members/slack_account_field.dart';
import 'package:nocsis/features/console/members/slack_link.dart';
import 'package:nocsis/features/console/members/slack_provider.dart';
import 'package:nocsis/features/console/members/member_name.dart';
import 'package:nocsis/features/console/members/teachers_provider.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/routes/dialog_page.dart';

class AddTeacherDialog extends ConsumerStatefulWidget {
  final String groupId;

  const AddTeacherDialog({super.key, required this.groupId});

  @override
  ConsumerState<AddTeacherDialog> createState() => _AddTeacherDialogState();
}

class _AddTeacherDialogState extends ConsumerState<AddTeacherDialog> {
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

    Teacher? added;
    try {
      final client = await container.read(apiClientProvider.future);
      final response = await client.apiV1GroupsGroupIdTeachersPost(
        groupId: widget.groupId,
        body: TeacherCreateJson(name: _name.text.trim()),
      );
      if (response.isSuccessful) added = response.body;
    } catch (_) {
      added = null;
    }
    if (added != null) {
      container.invalidate(teachersProvider(widget.groupId));
      // 先生は加わったので、結びつけを保存できなくても閉じる。表や編集で、設定していないと分かる。
      // ここで失敗にすると、送り直して同じ先生を2回加えてしまう
      await _saveSlack(container, added.id);
    }
    if (!mounted) return;

    if (added != null) {
      closeDialog(context);
      return;
    }

    setState(() {
      _submitting = false;
      _error = '追加できませんでした。';
    });
  }

  Future<void> _saveSlack(ProviderContainer container, String teacherId) async {
    final slack = _slack;
    if (slack == null || !slack.changed) return;
    await saveSlackLink(
      await container.read(apiClientProvider.future),
      groupId: widget.groupId,
      memberId: teacherId,
      slackUserId: slack.slackUserId,
    );
    container.invalidate(slackLinksProvider(widget.groupId));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('先生を追加'),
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
