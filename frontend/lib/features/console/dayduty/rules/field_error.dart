import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// 入力欄の下に出すエラー。[InputDecoration.error] に渡す
class FieldError extends StatelessWidget {
  final String message;

  const FieldError(this.message, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.error;
    return Semantics(
      liveRegion: true,
      child: Row(
        spacing: 8,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Symbols.error, size: 16, color: color),
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodySmall?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}
