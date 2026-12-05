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

/// 先生の名前と、連携しているサービスのアカウントを変える
class EditTeacherDialog extends ConsumerStatefulWidget {
  final String groupId;
  final Teacher teacher;

  const EditTeacherDialog({
    super.key,
    required this.groupId,
    required this.teacher,
  });

  @override
  ConsumerState<EditTeacherDialog> createState() => _EditTeacherDialogState();
}

class _EditTeacherDialogState extends ConsumerState<EditTeacherDialog> {
  late final _name = TextEditingController(text: widget.teacher.name);

  /// Slack と連携していなければ、欄を出さないので null
  SlackAccountChoice? _slack;

  bool _submitting = false;
  String? _error;

  bool get _nameChanged => _name.text.trim() != widget.teacher.name;

  bool get _canSubmit =>
      !_submitting &&
      isValidMemberName(_name.text) &&
      (_slack?.valid ?? true) &&
      (_nameChanged || (_slack?.changed ?? false));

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

    var succeeded = true;
    if (_nameChanged) {
      try {
        final client = await container.read(apiClientProvider.future);
        final response = await client.apiV1GroupsGroupIdTeachersTeacherIdPatch(
          groupId: widget.groupId,
          teacherId: widget.teacher.id,
          body: TeacherPatchJson(name: _name.text.trim()),
        );
        succeeded = response.isSuccessful;
      } catch (_) {
        succeeded = false;
      }
      if (succeeded) container.invalidate(teachersProvider(widget.groupId));
    }
    if (succeeded) succeeded = await _saveSlack(container);
    if (!mounted) return;

    if (succeeded) {
      closeDialog(context);
      return;
    }

    // ほかの人が消したなど、一覧が古いせいで失敗したのかもしれないので読み直す
    ref.invalidate(teachersProvider(widget.groupId));
    setState(() {
      _submitting = false;
      _error = '保存できませんでした。';
    });
  }

  /// Slack アカウントを変えていれば保存する。成功したかを返す
  Future<bool> _saveSlack(ProviderContainer container) async {
    final slack = _slack;
    if (slack == null || !slack.changed) return true;
    final succeeded = await saveSlackLink(
      await container.read(apiClientProvider.future),
      groupId: widget.groupId,
      memberId: widget.teacher.id,
      slackUserId: slack.slackUserId,
    );
    container.invalidate(slackLinksProvider(widget.groupId));
    return succeeded;
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('先生を編集'),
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
                memberId: widget.teacher.id,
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
          child: const Text('保存'),
        ),
      ],
    );
  }
}
