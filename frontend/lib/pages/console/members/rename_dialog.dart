import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/pages/console/members/member_name.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/members.dart';
import 'package:nocsis/routes/dialog_page.dart';

/// URL の生徒が一覧にいれば作る。読み込み中や、いないときは何も出さない
class MemberBuilder extends ConsumerWidget {
  final String groupId;
  final String memberId;
  final Widget Function(Member member) builder;

  const MemberBuilder({
    super.key,
    required this.groupId,
    required this.memberId,
    required this.builder,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final member = ref
        .watch(membersProvider(groupId))
        .value
        ?.where((m) => m.id == memberId)
        .firstOrNull;
    return member == null ? const SizedBox.shrink() : builder(member);
  }
}

class RenameMemberDialog extends ConsumerStatefulWidget {
  final String groupId;
  final Member member;

  const RenameMemberDialog({
    super.key,
    required this.groupId,
    required this.member,
  });

  @override
  ConsumerState<RenameMemberDialog> createState() => _RenameMemberDialogState();
}

class _RenameMemberDialogState extends ConsumerState<RenameMemberDialog> {
  late final _name = TextEditingController(text: widget.member.name);
  bool _submitting = false;
  String? _error;

  bool get _canSubmit => !_submitting && isValidMemberName(_name.text);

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

    bool succeeded;
    try {
      final client = await ref.read(apiClientProvider.future);
      final response = await client.apiV1GroupsGroupIdMembersMemberIdPatch(
        groupId: widget.groupId,
        memberId: widget.member.id,
        body: MemberPatchJson(name: _name.text.trim()),
      );
      succeeded = response.isSuccessful;
    } catch (_) {
      succeeded = false;
    }
    if (!mounted) return;

    if (succeeded) {
      ref.invalidate(membersProvider(widget.groupId));
      closeDialog(context);
      return;
    }

    setState(() {
      _submitting = false;
      _error = '名前を変更できませんでした。';
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('名前を変更'),
      content: SizedBox(
        width: 400,
        child: TextField(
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
