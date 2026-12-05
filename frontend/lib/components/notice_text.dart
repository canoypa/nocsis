import 'package:material_ui/material_ui.dart';

/// 中身の代わりに出す短い知らせ。読み込めなかった、見つからなかったなど
class NoticeText extends StatelessWidget {
  final String text;

  const NoticeText(this.text, {super.key});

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
