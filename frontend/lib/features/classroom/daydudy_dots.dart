import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:nocsis/features/classroom/daydudy_rotation.dart';

class DaydudyDots extends StatelessWidget {
  const DaydudyDots({
    super.key,
    required this.count,
    required this.rotation,
    required this.dot,
  });

  final int count;
  final DaydudyRotation rotation;
  final double dot;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: dot,
      width: double.infinity,
      child: CustomPaint(
        painter: _DotsPainter(
          count: count,
          rotation: rotation,
          dot: dot,
          active: colorScheme.primary,
          track: colorScheme.outline,
        ),
      ),
    );
  }
}

class _DotsPainter extends CustomPainter {
  _DotsPainter({
    required this.count,
    required this.rotation,
    required this.dot,
    required this.active,
    required this.track,
  });

  final int count;
  final DaydudyRotation rotation;
  final double dot;
  final Color active;
  final Color track;

  double get _pill => dot * 6;
  double get _gap => dot;
  double get _pitch => dot + _gap;

  @override
  void paint(Canvas canvas, Size size) {
    final d = dot, pill = _pill, gap = _gap, pitch = _pitch;
    final k = Curves.easeInOutCubicEmphasized.transform(
      rotation.changeProgress,
    );
    final idx = rotation.current;
    final next = rotation.next;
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
            shape.left + shape.width * rotation.stillProgress,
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
