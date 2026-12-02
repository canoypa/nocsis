import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/pages/console/members/link_column.dart';
import 'package:nocsis/pages/console/members/links.dart';
import 'package:nocsis/pages/console/members/member_name.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/members.dart';
import 'package:nocsis/routes/dialog_page.dart';

/// URL の生徒が一覧にいれば作る。読み込み中は何も出さない。
/// 一覧を読めたのにいない (消された人や、URL の打ち間違い) か、読めなかったときは、開くものがないので閉じる
class MemberBuilder extends ConsumerStatefulWidget {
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
  ConsumerState<MemberBuilder> createState() => _MemberBuilderState();
}

class _MemberBuilderState extends ConsumerState<MemberBuilder> {
  /// 閉じるのは1回だけ。closeDialog は履歴を戻すので、2回呼ぶと後ろの画面まで戻る
  var _closing = false;

  @override
  Widget build(BuildContext context) {
    final members = ref.watch(membersProvider(widget.groupId));
    final member = members.value
        ?.where((m) => m.id == widget.memberId)
        .firstOrNull;
    if (member != null) return widget.builder(member);

    if (!members.isLoading && !_closing) {
      _closing = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) closeDialog(context);
      });
    }
    return const SizedBox.shrink();
  }
}

/// 生徒の名前と、連携しているサービスのアカウントを変える
class EditMemberDialog extends ConsumerStatefulWidget {
  final String groupId;
  final Member member;

  const EditMemberDialog({
    super.key,
    required this.groupId,
    required this.member,
  });

  @override
  ConsumerState<EditMemberDialog> createState() => _EditMemberDialogState();
}

class _EditMemberDialogState extends ConsumerState<EditMemberDialog> {
  late final _name = TextEditingController(text: widget.member.name);
  final _links = MemberLinkEdits();
  bool _submitting = false;
  String? _error;

  bool get _nameChanged => _name.text.trim() != widget.member.name;

  bool get _canSubmit =>
      !_submitting &&
      isValidMemberName(_name.text) &&
      _links.valid &&
      (_nameChanged || _links.changed);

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

    var succeeded = true;
    if (_nameChanged) {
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
      if (succeeded) ref.invalidate(membersProvider(widget.groupId));
    }
    if (succeeded) succeeded = await _links.save(widget.member.id);
    if (!mounted) return;

    if (succeeded) {
      closeDialog(context);
      return;
    }

    // ほかの人が消したなど、一覧が古いせいで失敗したのかもしれないので読み直す
    ref.invalidate(membersProvider(widget.groupId));
    setState(() {
      _submitting = false;
      _error = '保存できませんでした。';
    });
  }

  @override
  Widget build(BuildContext context) {
    final links = ref.watch(memberLinksProvider(widget.groupId));

    return AlertDialog(
      title: const Text('メンバーを編集'),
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
                widget.member,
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
          child: const Text('保存'),
        ),
      ],
    );
  }
}
