import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

class DaydudyRotation extends StatefulWidget {
  const DaydudyRotation({super.key, required this.names, required this.child});

  final List<String> names;
  final Widget child;

  static const still = Duration(seconds: 3);
  static const change = Duration(milliseconds: 700);

  @override
  State<DaydudyRotation> createState() => _DaydudyRotationState();
}

class _DaydudyRotationState extends State<DaydudyRotation>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: _cycle,
  );

  Duration get _cycle =>
      (DaydudyRotation.still + DaydudyRotation.change) * widget.names.length;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(DaydudyRotation oldWidget) {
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
    return _DaydudyScope(
      names: widget.names,
      controller: _controller,
      child: widget.child,
    );
  }
}

class _DaydudyScope extends InheritedWidget {
  const _DaydudyScope({
    required this.names,
    required this.controller,
    required super.child,
  });

  final List<String> names;
  final AnimationController controller;

  _Step get step =>
      _Step.at(controller.duration! * controller.value, names.length);

  static _DaydudyScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_DaydudyScope>()!;

  @override
  bool updateShouldNotify(_DaydudyScope oldWidget) =>
      !listEquals(oldWidget.names, names);
}

TextStyle _nameStyle(BuildContext context) =>
    Theme.of(context).textTheme.titleMedium!;

double _dotSize(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(_nameStyle(context).fontSize!) / 6;

class DaydudyName extends StatelessWidget {
  const DaydudyName({super.key, required this.iconSize});

  final double iconSize;

  static const iconGap = 8.0;

  @override
  Widget build(BuildContext context) {
    final scope = _DaydudyScope.of(context);
    final names = scope.names;
    final style = _nameStyle(context);

    if (names.isEmpty) return const SizedBox();
    if (names.length == 1) return _row(Text(names.single, style: style));

    return AnimatedBuilder(
      animation: scope.controller,
      builder: (context, _) {
        final step = scope.step;
        return _row(
          Expanded(
            child: Opacity(
              opacity: step.nameOpacity,
              child: Text(names[step.shown], style: style, maxLines: 1),
            ),
          ),
        );
      },
    );
  }

  Widget _row(Widget name) {
    return Row(
      spacing: iconGap,
      children: [
        // 中央そろえのままでは、和文の字面が下に寄っているぶんアイコンが上がって見えるので、上に余白をとって少し下げている。
        // ベースラインでそろえると、アイコンはさらに上がってしまう。
        Padding(
          padding: EdgeInsets.only(top: iconSize / 12),
          child: Icon(Symbols.person_pin, size: iconSize),
        ),
        name,
      ],
    );
  }
}

class DaydudyDots extends StatelessWidget {
  const DaydudyDots({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = _DaydudyScope.of(context);
    if (scope.names.length < 2) return const SizedBox();

    final dot = _dotSize(context);
    final colorScheme = Theme.of(context).colorScheme;
    // 点の高さだけの行にすると、上下に並ぶものと詰まって見えるので、文字の行と同じように上下に余白を含めている。
    return SizedBox(
      height: dot * 3,
      width: double.infinity,
      child: Center(
        child: SizedBox(
          height: dot,
          width: double.infinity,
          child: AnimatedBuilder(
            animation: scope.controller,
            builder: (context, _) => CustomPaint(
              painter: _DotsPainter(
                count: scope.names.length,
                step: scope.step,
                dot: dot,
                active: colorScheme.primary,
                track: colorScheme.outline,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Step {
  const _Step({
    required this.current,
    required this.next,
    required this.fill,
    required this.progress,
    required this.shown,
    required this.nameOpacity,
  });

  factory _Step.at(Duration elapsed, int count) {
    // 秒を小数で割ると、替わり目ちょうどの時刻に見せる人と切り替えの進み具合が食い違うので、整数のマイクロ秒で割っている。
    final still = DaydudyRotation.still.inMicroseconds;
    final change = DaydudyRotation.change.inMicroseconds;
    final micros = elapsed.inMicroseconds;
    final index = (micros ~/ (still + change)) % count;
    final phase = micros % (still + change);
    final next = (index + 1) % count;
    if (phase < still) {
      return _Step(
        current: index,
        next: next,
        fill: phase / still,
        progress: 0,
        shown: index,
        nameOpacity: 1,
      );
    }
    const fadeOut = 0.3;
    final t = (phase - still) / change;
    return _Step(
      current: index,
      next: next,
      fill: 1,
      progress: Curves.easeInOutCubicEmphasized.transform(t),
      shown: t < fadeOut ? index : next,
      nameOpacity: t < fadeOut
          ? 1 - Easing.emphasizedAccelerate.transform(t / fadeOut)
          : Easing.emphasizedDecelerate.transform(
              (t - fadeOut) / (1 - fadeOut),
            ),
    );
  }

  final int current;

  final int next;

  final double fill;

  final double progress;

  final int shown;

  final double nameOpacity;
}

class _DotsPainter extends CustomPainter {
  _DotsPainter({
    required this.count,
    required this.step,
    required this.dot,
    required this.active,
    required this.track,
  });

  final int count;
  final _Step step;
  final double dot;
  final Color active;
  final Color track;

  double get _pill => dot * 6;
  double get _gap => dot;
  double get _pitch => dot + _gap;

  @override
  void paint(Canvas canvas, Size size) {
    final d = dot, pill = _pill, gap = _gap, pitch = _pitch;
    final k = step.progress;
    final idx = step.current;
    final next = step.next;
    final leaving = Color.lerp(active, track, k)!;
    // 行の幅いっぱいに並べると端の点が途中で欠けるので、点がちょうど収まる幅で区切り、余りは右に空けている。
    final slots = math.max(
      1,
      ((size.width + gap - (pill - d)) / pitch).floor(),
    );
    final windowWidth = slots * pitch - gap + (pill - d);
    final center = (slots - 1) ~/ 2;
    final maxScroll = math.max(0, count - slots) * pitch;

    void drawDot(RRect shape, {required bool current}) {
      canvas.drawRRect(shape, Paint()..color = track);
      if (!current) return;
      canvas
        ..save()
        ..clipRRect(shape)
        ..drawRect(
          Rect.fromLTRB(
            shape.left,
            shape.top,
            shape.left + shape.width * step.fill,
            shape.bottom,
          ),
          Paint()..color = leaving,
        )
        ..restore();
    }

    RRect shapeAt(double cx, double width, double height) => RRect.fromLTRBR(
      cx - width / 2,
      (d - height) / 2,
      cx + width / 2,
      (d + height) / 2,
      Radius.circular(height / 2),
    );

    if (next == 0 && maxScroll > 0) {
      // 並びを消して出し直すと突然切り替わって見えるので、同じ位置の点どうしで形を移している。
      double before(int j) =>
          j == slots - 1 ? pill : d * _edgeScale(d / 2 + j * pitch, 2, d);
      double after(int j) =>
          j == 0 ? pill : d * _edgeScale(d / 2 + (slots - 1 - j) * pitch, 2, d);
      var x = 0.0;
      for (var j = 0; j < slots; j++) {
        final width = _lerp(before(j), after(j), k);
        final height = _lerp(math.min(before(j), d), math.min(after(j), d), k);
        final slotWidth = _lerp(
          j == slots - 1 ? pill : d,
          j == 0 ? pill : d,
          k,
        );
        drawDot(
          shapeAt(x + slotWidth / 2, width, height),
          current: j == slots - 1,
        );
        x += slotWidth + gap;
      }
      return;
    }

    double widthOf(int i) =>
        i == idx ? _lerp(pill, d, k) : (i == next ? _lerp(d, pill, k) : d);
    final position = idx + k;
    final scroll = ((position - center) * pitch).clamp(
      0.0,
      maxScroll.toDouble(),
    );
    final rest = maxScroll / pitch;
    final farLeft = maxScroll == 0
        ? 0.0
        : (position - center + 2).clamp(0.0, 2.0);
    final farRight = maxScroll == 0
        ? 0.0
        : (rest - (position - center) + 2).clamp(0.0, 2.0);

    var left = -scroll;
    for (var i = 0; i < count; i++) {
      final width = widthOf(i);
      var cx = left + width / 2;
      left += width + gap;
      // 並びの端で切り取ると点が途中で欠けて見えるので、端に留めたまま縮めている。
      if (cx <= d / 2 - pitch || cx >= windowWidth - d / 2 + pitch) continue;
      double w, h;
      if (width > d) {
        w = width;
        h = d;
      } else {
        final r =
            d /
            2 *
            math.min(
              _edgeScale(cx, farLeft, d),
              _edgeScale(windowWidth - cx, farRight, d),
            );
        if (r <= 0.01) continue;
        cx = cx.clamp(r, windowWidth - r);
        w = h = 2 * r;
      }
      drawDot(shapeAt(cx, w, h), current: i == idx);
    }
  }

  @override
  bool shouldRepaint(_DotsPainter oldDelegate) => true;
}

double _lerp(double a, double b, double t) => a + (b - a) * t;

// 大きさを3段より細かく分けても見分けられないので、3段にしている。
const _slotScales = [
  [1.0, 1.0],
  [0.75, 1.0],
  [0.5, 0.75],
];

double _slotScale(int slot, double far) {
  if (slot >= 2) return 1;
  final f = far.clamp(0.0, _slotScales.length - 1.0);
  final i = f.floor().clamp(0, _slotScales.length - 2);
  return _lerp(_slotScales[i][slot], _slotScales[i + 1][slot], f - i);
}

double _edgeScale(double edge, double far, double dot) {
  final pitch = dot * 2;
  final u = ((edge - dot / 2) / pitch).clamp(-1.0, 2.0);
  if (u < 0) return _slotScale(0, far) * (1 + u);
  final i = u.floor().clamp(0, 1);
  return _lerp(_slotScale(i, far), _slotScale(i + 1, far), u - i);
}
