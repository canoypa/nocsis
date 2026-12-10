import 'package:material_ui/material_ui.dart';

/// 狭い幅ではボタンを次の行に回す
class ActionRow extends StatelessWidget {
  final bool compact;
  final Widget content;
  final Widget action;

  const ActionRow({
    super.key,
    required this.compact,
    required this.content,
    required this.action,
  });

  @override
  Widget build(BuildContext context) {
    if (compact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [content, const SizedBox(height: 8), action],
      );
    }
    return Row(
      children: [
        Expanded(child: content),
        const SizedBox(width: 16),
        action,
      ],
    );
  }
}
