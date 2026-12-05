import 'package:material_ui/material_ui.dart';

/// 中身の代わりに出す短い知らせ。読み込めなかった、見つからなかったなど
class NoticeText extends StatelessWidget {
  final String text;
  final TextAlign? textAlign;

  const NoticeText(this.text, {super.key, this.textAlign});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Text(
      text,
      textAlign: textAlign,
      style: theme.textTheme.bodyMedium?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}
