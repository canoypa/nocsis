import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/pages/console/members/link_column.dart';
import 'package:nocsis/pages/console/members/links.dart';
import 'package:nocsis/pages/console/members/member_name.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/members.dart';
import 'package:nocsis/routes/dialog_page.dart';

class AddMemberDialog extends ConsumerStatefulWidget {
  final String groupId;

  const AddMemberDialog({super.key, required this.groupId});

  @override
  ConsumerState<AddMemberDialog> createState() => _AddMemberDialogState();
}

class _AddMemberDialogState extends ConsumerState<AddMemberDialog> {
  final _name = TextEditingController();
  final _links = MemberLinkEdits();
  bool _submitting = false;
  String? _error;

  bool get _canSubmit =>
      !_submitting && isValidMemberName(_name.text) && _links.valid;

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

    Member? added;
    try {
      final client = await ref.read(apiClientProvider.future);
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
      ref.invalidate(membersProvider(widget.groupId));
      // 生徒は加わったので、結びつけを保存できなくても閉じる。表や編集で、設定していないと分かる。
      // ここで失敗にすると、送り直して同じ生徒を2回加えてしまう
      await _links.save(added.id);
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

  @override
  Widget build(BuildContext context) {
    final links = ref.watch(memberLinksProvider(widget.groupId));

    return AlertDialog(
      title: const Text('メンバーを追加'),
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
            for (final (index, link) in links.indexed)
              link.field(
                context,
                null,
                (edit) => setState(() => _links.set(index, edit)),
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
