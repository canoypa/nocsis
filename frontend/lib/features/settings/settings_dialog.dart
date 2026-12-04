import 'package:material_ui/material_ui.dart';
import 'package:nocsis/core/window_size_class.dart';
import 'package:nocsis/routes/dialog_page.dart';

/// 設定の変更のダイアログ。M3 の基本のダイアログで、どの幅でも同じ形にする。
/// スマホでも全画面にしないのは、全画面では確定のボタンが右上に来て、親指が届かないから
class SettingsDialog extends StatelessWidget {
  /// M3 の基本のダイアログの幅の上限
  static const width = 560.0;

  final String title;
  final Widget content;
  final List<Widget> actions;

  const SettingsDialog({
    super.key,
    required this.title,
    required this.content,
    required this.actions,
  });

  @override
  Widget build(BuildContext context) {
    final compact = context.windowSizeClass < .medium;

    return AlertDialog(
      insetPadding: compact ? const EdgeInsets.all(16) : null,
      title: Text(title),
      // 見出しとボタンは動かさず、中身だけをスクロールする
      content: SingleChildScrollView(
        child: SizedBox(width: width - 48, child: content),
      ),
      actions: actions,
    );
  }
}

/// 取り消しのボタン。送っている間も押せる
class SettingsDialogCancelButton extends StatelessWidget {
  const SettingsDialogCancelButton({super.key});

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: () => closeDialog(context),
      child: const Text('キャンセル'),
    );
  }
}

/// 補足の文
class SettingsDialogSupportingText extends StatelessWidget {
  final String text;

  const SettingsDialogSupportingText(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      style: theme.textTheme.bodyMedium?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}

/// 入力欄と関係ない失敗。欄から離して、ダイアログの中に出す
class SettingsDialogError extends StatelessWidget {
  final String text;

  const SettingsDialogError(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      liveRegion: true,
      child: Text(
        text,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.error,
        ),
      ),
    );
  }
}
