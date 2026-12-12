import 'package:nocsis/core/unexpected_failure.dart';
import 'package:nocsis/components/problem_notice.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/basic_dialog.dart';
import 'package:nocsis/core/dialog.dart';
import 'package:nocsis/features/console/members/member_name.dart';
import 'package:nocsis/features/console/members/slack_account_field.dart';
import 'package:nocsis/features/console/members/slack_link.dart';
import 'package:nocsis/features/console/members/slack_provider.dart';
import 'package:nocsis/generated/api_client/api.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/current_group_id.dart';
import 'package:nocsis/providers/pending_operations.dart';
import 'package:riverpod_annotation/experimental/scope.dart';

/// 名前を保存し、保存した人の ID を返す。保存できなければ null
typedef SaveMemberName = Future<String?> Function(
  ProviderContainer container,
  String name,
);

/// メンバー (生徒か先生) の名前と、連携しているサービスのアカウントを入れるダイアログ。追加にも編集にも使う
@Dependencies([currentGroupId])
class MemberFormDialog extends ConsumerStatefulWidget {
  final String title;
  final String submitLabel;

  /// 編集する人の ID。追加のときは null
  final String? memberId;

  /// 編集する人の今の名前。見つからなければ null。追加のときは空の名前
  final AsyncValue<String?> savedName;

  /// 名前が変わったときに呼ぶ
  final SaveMemberName saveName;

  /// 編集する人が見つからないときの知らせ。追加のときは出ない
  final String notFound;

  const MemberFormDialog({
    super.key,
    required this.title,
    required this.submitLabel,
    required this.memberId,
    required this.savedName,
    required this.saveName,
    this.notFound = '',
  });

  @override
  ConsumerState<MemberFormDialog> createState() => _MemberFormDialogState();
}

class _MemberFormDialogState extends ConsumerState<MemberFormDialog> {
  final _name = TextEditingController();
  final _focus = FocusNode();
  bool _filled = false;

  /// Slack と連携していなければ、欄を出さないので null
  SlackAccountChoice? _slack;

  bool _submitting = false;
  bool _problem = false;

  @override
  void dispose() {
    _name.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _submit(String groupId, String savedName) async {
    setState(() {
      _submitting = true;
      _problem = false;
    });

    final container = ProviderScope.containerOf(context, listen: false);
    final name = _name.text.trim();
    final operations = container.read(pendingOperationsProvider);
    final exitRequests = operations.exitRequests;
    final succeeded = await operations.run(() async {
      final Api client;
      try {
        client = await container.read(apiClientProvider.future);
      } catch (error, stack) {
        reportUnexpected(error, stack);
        return false;
      }
      final memberId = name == savedName
          ? widget.memberId
          : await widget.saveName(container, name);
      if (memberId == null) return false;
      final slackSaved = await _saveSlack(container, client, groupId, memberId);
      // 追加した人は加わったので、Slack アカウントを保存できなくても閉じる。表や編集で、設定していないと分かる。
      // ここで失敗にすると、送り直して同じ人を2回加えてしまう
      return slackSaved || widget.memberId == null;
    });
    if (!mounted) return;

    if (succeeded) {
      // 送っている間に閉じようとしていたら (キャンセル・Esc・ブラウザの戻る)、結果を待っていたそちらが閉じる。
      // ここでも閉じると、履歴を2つ戻る
      if (operations.exitRequests == exitRequests) closeDialog(context);
      return;
    }
    // フォーカスは ProblemNotice が自分へ移す
    setState(() {
      _submitting = false;
      _problem = true;
    });
  }

  /// Slack アカウントを変えていれば保存する。成功したかを返す
  Future<bool> _saveSlack(
    ProviderContainer container,
    Api client,
    String groupId,
    String memberId,
  ) async {
    final slack = _slack;
    if (slack == null || !slack.changed) return true;
    final succeeded = await saveSlackLink(
      client,
      groupId: groupId,
      memberId: memberId,
      slackUserId: slack.slackUserId,
    );
    container.invalidate(slackLinksProvider(groupId));
    return succeeded;
  }

  void _focusAtEnd() {
    _focus.requestFocus();
    // Web では requestFocus で入れると全選択になる。autofocus のときと同じく、カーソルを末尾に置く
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _name.selection = TextSelection.collapsed(offset: _name.text.length);
    });
  }

  @override
  Widget build(BuildContext context) {
    final groupId = ref.watch(currentGroupIdProvider);
    final savedName = widget.savedName.value;
    if (savedName != null && !_filled) {
      _name.value = TextEditingValue(
        text: savedName,
        selection: TextSelection.collapsed(offset: savedName.length),
      );
      _filled = true;
      // 読み込むまで欄は押せず、autofocus では URL を直接開いたときに入らない。押せるようになってから入れる
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focusAtEnd();
      });
    }
    final canSubmit =
        savedName != null &&
        !_submitting &&
        isValidMemberName(_name.text) &&
        (_slack?.valid ?? true) &&
        (_name.text.trim() != savedName || (_slack?.changed ?? false));
    void submit() => _submit(groupId, savedName!);

    return switch (widget.savedName) {
      AsyncValue(hasValue: true) when savedName == null => BasicDialogNotice(
        title: widget.title,
        text: widget.notFound,
      ),
      AsyncValue(hasError: true, hasValue: false) => BasicDialogNotice(
        title: widget.title,
        text: unexpectedProblemMessage,
      ),
      _ => BasicDialog(
        title: widget.title,
        // 名前と Slack アカウントのどちらを保存できなかったかは分からないので、欄に付けない
        problem: _problem,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            TextField(
              controller: _name,
              focusNode: _focus,
              enabled: savedName != null && !_submitting,
              maxLength: 50,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => canSubmit ? submit() : null,
              decoration: const InputDecoration(labelText: '名前'),
            ),
            if (savedName != null &&
                ref.watch(connectedSlackMembersProvider(groupId)) != null)
              SlackAccountField(
                groupId: groupId,
                memberId: widget.memberId,
                onChanged: (choice) => setState(() => _slack = choice),
              ),
          ],
        ),
        actions: [
          const BasicDialogCancelButton(),
          TextButton(
            onPressed: canSubmit ? submit : null,
            child: Text(widget.submitLabel),
          ),
        ],
      ),
    };
  }
}
