import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';

class ToggleDay extends StatelessWidget {
  final String label;
  final void Function() onClickRight;
  final void Function() onClickLeft;

  const ToggleDay({
    super.key,
    required this.label,
    required this.onClickRight,
    required this.onClickLeft,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        IconButton(
          icon: const Icon(Symbols.navigate_before),
          onPressed: onClickLeft,
        ),
        Text(label),
        IconButton(
          icon: const Icon(Symbols.navigate_next),
          onPressed: onClickRight,
        ),
      ],
    );
  }
}
