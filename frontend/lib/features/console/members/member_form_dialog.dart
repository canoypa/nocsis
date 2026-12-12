import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/basic_dialog.dart';
import 'package:nocsis/core/dialog.dart';
import 'package:nocsis/core/in_app_navigation.dart';
import 'package:nocsis/features/console/members/member_name.dart';
import 'package:nocsis/features/console/members/slack_account_field.dart';
import 'package:nocsis/features/console/members/slack_link.dart';
import 'package:nocsis/features/console/members/slack_provider.dart';
import 'package:nocsis/generated/api_client/api.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/current_group_id.dart';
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

  /// 編集する人が見つからないときと、読み込めなかったときの知らせ。追加のときは出ない
  final String notFound;
  final String loadFailed;

  final String saveFailed;

  const MemberFormDialog({
    super.key,
    required this.title,
    required this.submitLabel,
    required this.memberId,
    required this.savedName,
    required this.saveName,
    this.notFound = '',
    this.loadFailed = '',
    required this.saveFailed,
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
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _submit(String groupId, String savedName) async {
    setState(() {
      _submitting = true;
      _error = null;
    });

    // 返事を待つ間に閉じられても、一覧は読み直し、失敗は SnackBar で知らせる
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    // 閉じるとこのダイアログの ProviderScope ごと捨てられ、それからは read できないので、待つ前に読んでおく
    final client = container.read(apiClientProvider.future);
    final name = _name.text.trim();
    final memberId = name == savedName
        ? widget.memberId
        : await widget.saveName(container, name);
    var succeeded = memberId != null;
    if (memberId != null) {
      final slackSaved = await _saveSlack(
        container,
        await client,
        groupId,
        memberId,
      );
      // 追加した人は加わったので、Slack アカウントを保存できなくても閉じる。表や編集で、設定していないと分かる。
      // ここで失敗にすると、送り直して同じ人を2回加えてしまう
      succeeded = slackSaved || widget.memberId == null;
    }
    // 閉じ始めたダイアログもしばらく mounted のままなので、mounted では見分けない
    if (!mounted ||
        !(ModalRoute.of(context)?.isCurrent ?? false) ||
        isLeavingToParent(context)) {
      if (!succeeded) {
        messenger.showSnackBar(SnackBar(content: Text(widget.saveFailed)));
      }
      return;
    }

    if (succeeded) {
      closeDialog(context);
      return;
    }
    setState(() {
      _submitting = false;
      _error = widget.saveFailed;
    });
    // 送る間は欄を押せなくしてフォーカスが外れるので、Enter で送り直せるよう戻す
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusAtEnd();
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
        text: widget.loadFailed,
      ),
      _ => BasicDialog(
        title: widget.title,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            TextField(
              controller: _name,
              focusNode: _focus,
              enabled: savedName != null && !_submitting,
              maxLength: 50,
              onChanged: (_) => setState(() => _error = null),
              onSubmitted: (_) => canSubmit ? submit() : null,
              decoration: const InputDecoration(labelText: '名前'),
            ),
            if (savedName != null &&
                ref.watch(connectedSlackMembersProvider(groupId)) != null)
              SlackAccountField(
                groupId: groupId,
                memberId: widget.memberId,
                onChanged: (choice) => setState(() {
                  _slack = choice;
                  _error = null;
                }),
              ),
            // 名前と Slack アカウントのどちらを保存できなかったかは分からないので、欄に付けない
            if (_error case final error?) BasicDialogError(error),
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
