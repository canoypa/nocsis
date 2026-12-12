import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/problem_notice.dart';
import 'package:nocsis/core/window_size_class.dart';
import 'package:nocsis/core/dialog.dart';

/// M3 の基本のダイアログ。どの幅でも同じ形にする。
/// スマホでも全画面にしないのは、全画面では確定のボタンが右上に来て、親指が届かないから
class BasicDialog extends StatelessWidget {
  /// M3 の基本のダイアログの幅の上限
  static const width = 560.0;

  final String title;
  final Widget content;
  final List<Widget> actions;

  /// 入力欄と関係ない失敗を、見出しの直下に出す
  final bool problem;

  const BasicDialog({
    super.key,
    required this.title,
    required this.content,
    required this.actions,
    this.problem = false,
  });

  @override
  Widget build(BuildContext context) {
    final compact = context.windowSizeClass < .medium;

    return AlertDialog(
      insetPadding: compact ? const EdgeInsets.all(16) : null,
      title: Text(title),
      // 見出しとボタンは動かさず、中身だけをスクロールする
      content: SingleChildScrollView(
        child: SizedBox(
          width: width - 48,
          // 失敗を出すときも消すときも同じ Column に入れておく。入れ物が替わると、TextField に入力中の文字が消える
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 16,
            children: [
              if (problem) const ProblemNotice(autofocus: true),
              content,
            ],
          ),
        ),
      ),
      actions: actions,
    );
  }
}

/// 取り消しのボタン。送っている間も押せる
class BasicDialogCancelButton extends StatelessWidget {
  const BasicDialogCancelButton({super.key});

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: () => closeDialog(context),
      child: const Text('キャンセル'),
    );
  }
}

/// 補足の文
class BasicDialogSupportingText extends StatelessWidget {
  final String text;

  const BasicDialogSupportingText(this.text, {super.key});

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
class BasicDialogError extends StatelessWidget {
  final String text;

  const BasicDialogError(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // 中身を中央に寄せる Column に置かれても、欄と同じ左端から書く
    return SizedBox(
      width: double.infinity,
      child: Semantics(
        liveRegion: true,
        child: Text(
          text,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.error,
          ),
        ),
      ),
    );
  }
}

/// 中身を出せないときの知らせ。欄が無くても Esc で閉じられるよう、閉じるボタンにフォーカスを入れる
class BasicDialogNotice extends StatelessWidget {
  final String title;
  final String text;

  const BasicDialogNotice({super.key, required this.title, required this.text});

  @override
  Widget build(BuildContext context) {
    return BasicDialog(
      title: title,
      content: BasicDialogSupportingText(text),
      actions: [
        TextButton(
          autofocus: true,
          onPressed: () => closeDialog(context),
          child: const Text('閉じる'),
        ),
      ],
    );
  }
}
