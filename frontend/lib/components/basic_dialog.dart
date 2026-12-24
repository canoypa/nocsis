import 'dart:ui';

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

  /// 補足の文。見出しと一緒に動かさない。中身を下まで送っても、何を選ぶのかが見える
  final String? supportingText;
  final Widget content;
  final List<Widget> actions;

  /// 入力欄と関係ない失敗を、見出しの直下に出す
  final bool problem;

  const BasicDialog({
    super.key,
    required this.title,
    this.supportingText,
    required this.content,
    required this.actions,
    this.problem = false,
  });

  @override
  Widget build(BuildContext context) {
    final compact = context.windowSizeClass < .medium;
    final supportingText = this.supportingText;

    return AlertDialog(
      insetPadding: compact ? const EdgeInsets.all(16) : null,
      title: supportingText == null
          ? Text(title)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 16,
              children: [
                Text(title),
                BasicDialogSupportingText(supportingText),
              ],
            ),
      // 線を端から端まで引けるよう、左右の余白はスクロールする中身の側に付ける
      contentPadding: const EdgeInsets.only(top: 16, bottom: 24),
      content: _ScrollableContent(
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

/// AlertDialog が文字の拡大に合わせて見出しの左右の余白を縮める割合。中身の左端を見出しとそろえるのに使う。
/// 文字が2倍以上なら 1/3 になる
double _paddingScale(BuildContext context) {
  final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
  return lerpDouble(1, 1 / 3, clampDouble(textScale, 1, 2) - 1)!;
}

/// 見出しとボタンは動かさず、中身だけをスクロールする。中身が収まらないときは、動かない所との境目に M3 の区切り線を引く
class _ScrollableContent extends StatefulWidget {
  final Widget child;

  const _ScrollableContent({required this.child});

  @override
  State<_ScrollableContent> createState() => _ScrollableContentState();
}

class _ScrollableContentState extends State<_ScrollableContent> {
  /// 線を引くときに、中身を線から離す間
  static const _gap = 16.0;

  bool _scrolls = false;

  @override
  Widget build(BuildContext context) {
    final line = _scrolls
        ? BorderSide(color: Theme.of(context).colorScheme.outlineVariant)
        : BorderSide.none;

    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (notification) {
        // 中の入力欄のスクロールは見ない
        if (notification.depth != 0) return false;
        // 自分で足した間は除き、中身そのものが収まるかで決める
        final gaps = _scrolls ? _gap * 2 : 0;
        final scrolls = notification.metrics.maxScrollExtent > gaps;
        if (scrolls != _scrolls) setState(() => _scrolls = scrolls);
        return false;
      },
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          border: Border(top: line, bottom: line),
        ),
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(
            horizontal: 24 * _paddingScale(context),
            vertical: _scrolls ? _gap : 0,
          ),
          child: widget.child,
        ),
      ),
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
