import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/basic_dialog.dart';
import 'package:nocsis/core/dialog.dart';
import 'package:nocsis/features/console/displays/display_name.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/current_group_id.dart';
import 'package:nocsis/providers/displays.dart';
import 'package:nocsis/providers/pending_operations.dart';
import 'package:riverpod_annotation/experimental/scope.dart';

/// 教室ディスプレイの名前を変える
@Dependencies([currentGroupId])
class RenameDisplayDialog extends ConsumerStatefulWidget {
  final String displayId;

  const RenameDisplayDialog({super.key, required this.displayId});

  @override
  ConsumerState<RenameDisplayDialog> createState() =>
      _RenameDisplayDialogState();
}

class _RenameDisplayDialogState extends ConsumerState<RenameDisplayDialog> {
  final _name = TextEditingController();
  final _focus = FocusNode();
  bool _filled = false;
  bool _submitting = false;
  bool _problem = false;

  @override
  void dispose() {
    _name.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _submit(String groupId) async {
    setState(() {
      _submitting = true;
      _problem = false;
    });

    final container = ProviderScope.containerOf(context, listen: false);
    final operations = container.read(pendingOperationsProvider);
    final exitRequests = operations.exitRequests;
    final succeeded = await operations.run(
      () async {
        try {
          final client = await container.read(apiClientProvider.future);
          final response = await client
              .apiV1GroupsGroupIdDisplaysDisplayIdPatch(
                groupId: groupId,
                displayId: widget.displayId,
                body: DisplayPatchJson(name: _name.text.trim()),
              );
          return response.isSuccessful;
        } catch (_) {
          return false;
        }
      },
    );
    if (succeeded) container.invalidate(displaysProvider(groupId));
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
    final displays = ref.watch(displaysProvider(groupId));
    // 登録を解除した端末は、名前を変えても使われないので開かない
    final display = displays.value
        ?.where((d) => d.id == widget.displayId && d.removedAt == null)
        .firstOrNull;
    if (display != null && !_filled) {
      _name.value = TextEditingValue(
        text: display.name,
        selection: TextSelection.collapsed(offset: display.name.length),
      );
      _filled = true;
      // 読み込むまで欄は押せず autofocus が効かないので、押せるようになってから入れる
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focusAtEnd();
      });
    }
    final canSubmit =
        display != null &&
        !_submitting &&
        _name.text.trim() != display.name &&
        isValidDisplayName(_name.text);

    return switch (displays) {
      AsyncValue(hasValue: true) when display == null => const _Notice(
        '教室ディスプレイが見つかりませんでした。',
      ),
      AsyncValue(hasError: true, hasValue: false) => const _Notice(
        '教室ディスプレイを読み込めませんでした。',
      ),
      _ => BasicDialog(
        title: '名前を変更',
        problem: _problem,
        content: TextField(
          controller: _name,
          focusNode: _focus,
          enabled: display != null && !_submitting,
          maxLength: 50,
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => canSubmit ? _submit(groupId) : null,
          decoration: const InputDecoration(labelText: '名前'),
        ),
        actions: [
          const BasicDialogCancelButton(),
          TextButton(
            onPressed: canSubmit ? () => _submit(groupId) : null,
            child: const Text('保存'),
          ),
        ],
      ),
    };
  }
}

/// 名前を変えられないときの知らせ
class _Notice extends StatelessWidget {
  final String text;

  const _Notice(this.text);

  @override
  Widget build(BuildContext context) {
    return BasicDialog(
      title: '名前を変更',
      content: BasicDialogSupportingText(text),
      actions: [
        // 欄が無いので、Esc で閉じられるようフォーカスを入れておく
        TextButton(
          autofocus: true,
          onPressed: () => closeDialog(context),
          child: const Text('閉じる'),
        ),
      ],
    );
  }
}
