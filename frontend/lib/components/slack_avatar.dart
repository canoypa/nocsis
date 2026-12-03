import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Slack のプロフィール画像。画像が無い人や読めないときは、人のアイコンを出す
class SlackAvatar extends StatelessWidget {
  final String? image;
  final double size;

  const SlackAvatar({super.key, required this.image, this.size = 40});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final placeholder = ColoredBox(
      color: colorScheme.surfaceContainerHighest,
      child: Icon(
        Symbols.person,
        size: size * 0.6,
        color: colorScheme.onSurfaceVariant,
      ),
    );
    final image = this.image;

    return ClipOval(
      child: SizedBox.square(
        dimension: size,
        child: image == null
            ? placeholder
            : Image.network(
                image,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => placeholder,
              ),
      ),
    );
  }
}
