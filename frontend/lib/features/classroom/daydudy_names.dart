import 'package:flutter/foundation.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/features/classroom/daydudy_dots.dart';
import 'package:nocsis/features/classroom/daydudy_rotation.dart';

class DaydudyNames extends StatefulWidget {
  const DaydudyNames({
    super.key,
    required this.names,
    required this.style,
    required this.iconSize,
  });

  final List<String> names;
  final TextStyle style;
  final double iconSize;

  @override
  State<DaydudyNames> createState() => _DaydudyNamesState();
}

class _DaydudyNamesState extends State<DaydudyNames>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: _cycle,
  );

  Duration get _cycle => DaydudyRotation.cycle(widget.names.length);

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(DaydudyNames oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(oldWidget.names, widget.names)) _start();
  }

  void _start() {
    _controller
      ..duration = _cycle
      ..value = 0;
    if (widget.names.length > 1) _controller.repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = widget.style;
    if (widget.names.length == 1) {
      return _layout(name: Text(widget.names.single, style: style));
    }

    final dot = MediaQuery.textScalerOf(context).scale(style.fontSize!) / 6;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final rotation = DaydudyRotation.at(
          _cycle * _controller.value,
          widget.names.length,
        );
        final (shown, opacity) = _fadeThrough(rotation);
        return _layout(
          name: Opacity(
            opacity: opacity,
            child: Text(widget.names[shown], style: style, maxLines: 1),
          ),
          dots: DaydudyDots(
            count: widget.names.length,
            rotation: rotation,
            dot: dot,
          ),
          spacing: dot,
        );
      },
    );
  }

  (int, double) _fadeThrough(DaydudyRotation rotation) {
    const fadeOut = 0.3;
    final t = rotation.changeProgress;
    if (t < fadeOut) {
      return (
        rotation.current,
        1 - Easing.emphasizedAccelerate.transform(t / fadeOut),
      );
    }
    return (
      rotation.next,
      Easing.emphasizedDecelerate.transform((t - fadeOut) / (1 - fadeOut)),
    );
  }

  Widget _layout({required Widget name, Widget? dots, double spacing = 0}) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      spacing: 8,
      children: [
        Text.rich(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Icon(Symbols.person_pin, size: widget.iconSize),
          ),
          style: widget.style,
        ),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: spacing,
            children: [name, ?dots],
          ),
        ),
      ],
    );
  }
}
