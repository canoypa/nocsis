import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/components/slack_account_field.dart';
import 'package:nocsis/core/slack_link.dart';
import 'package:nocsis/providers/slack.dart';
import 'package:nocsis/core/member_name.dart';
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

  /// Slack と連携していなければ、欄を出さないので null
  SlackAccountChoice? _slack;

  bool _submitting = false;
  String? _error;

  bool get _nameChanged => _name.text.trim() != widget.member.name;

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
        final response = await client.apiV1GroupsGroupIdMembersMemberIdPatch(
          groupId: widget.groupId,
          memberId: widget.member.id,
          body: MemberPatchJson(name: _name.text.trim()),
        );
        succeeded = response.isSuccessful;
      } catch (_) {
        succeeded = false;
      }
      if (succeeded) container.invalidate(membersProvider(widget.groupId));
    }
    if (succeeded) succeeded = await _saveSlack(container, widget.member.id);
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
            if (ref.watch(connectedSlackMembersProvider(widget.groupId)) !=
                null)
              SlackAccountField(
                groupId: widget.groupId,
                member: widget.member,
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
