import 'package:material_ui/material_ui.dart';

/// 枠線で囲んだ一覧。項目の間に区切り線を引く
class OutlinedList extends StatelessWidget {
  final List<Widget> children;

  const OutlinedList({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    final divider = Divider(
      height: 1,
      color: Theme.of(context).colorScheme.outlineVariant,
    );

    return Card.outlined(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, child) in children.indexed) ...[
            if (index > 0) divider,
            child,
          ],
        ],
      ),
    );
  }
}
