import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// 2人以上の日の日直。名前を1人ずつ出し、名前の下に何人目かの印を出す。
///
/// 1人を [still] 見せ、[change] かけて次の人へ替わる。人数で時間は変えない。
/// 名前は M3 の fade through で替わる。印は点が人数ぶん並び、今の人は名前1文字ぶんの横長の丸で、見せている間に満ちていく。
class DaydudyRotation extends StatefulWidget {
  const DaydudyRotation({super.key, required this.names, required this.style});

  final List<String> names;
  final TextStyle style;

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
  )..repeat();

  Duration get _cycle =>
      (DaydudyRotation.still + DaydudyRotation.change) * widget.names.length;

  @override
  void didUpdateWidget(DaydudyRotation oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(oldWidget.names, widget.names)) {
      // value を変えると止まるので、0 に戻してから回し直す。
      _controller
        ..duration = _cycle
        ..value = 0
        ..repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final style = widget.style;
    final textScaler = MediaQuery.textScalerOf(context);
    // 印の点の大きさ。今の人の丸は名前1文字ぶん (点6つ分) の長さ。
    final dot = textScaler.scale(style.fontSize!) / 6;
    final painter = TextPainter(
      text: TextSpan(text: '山', style: style),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
    )..layout();
    final lineHeight = painter.height;
    painter.dispose();

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final step = _Step.at(_cycle * _controller.value, widget.names.length);
        return Stack(
          clipBehavior: Clip.none,
          fit: StackFit.passthrough,
          children: [
            Opacity(
              opacity: step.nameOpacity,
              child: Text(widget.names[step.shown], style: style, maxLines: 1),
            ),
            // 名前と時計の間の空きに重ねる。1人の日と行の高さを変えない。
            Positioned(
              left: 0,
              right: 0,
              top: lineHeight + dot,
              height: dot,
              child: CustomPaint(
                painter: _DotsPainter(
                  count: widget.names.length,
                  step: step,
                  dot: dot,
                  active: colorScheme.primary,
                  track: colorScheme.outline,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// ある時刻の、何人目を見せているか・次へどれだけ移ったか。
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
    // 境目で人と替わり具合がずれないよう、整数のマイクロ秒で割る。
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
    // fade through: 替わる時間の初めの 3 割で今の名前が消え、残りで次の名前が出る。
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

  /// 今の人
  final int current;

  /// 次の人
  final int next;

  /// 今の人の丸の満ち具合 (0〜1)
  final double fill;

  /// 次の人へ移った割合 (0〜1)。見せている間は 0。
  final double progress;

  /// 名前を出している人
  final int shown;

  final double nameOpacity;
}

/// 何人目かの印。
///
/// 行に入る数の枠を窓にして並べる。入りきらない日は、丸が窓の真ん中の枠まで来たら列が流れる。
/// 点は今の人から遠ざかるほど小さい ([_slotScale])。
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
    // 替わる間に、今の人の丸の色はトラックの色へ移る。
    final leaving = Color.lerp(active, track, k)!;
    // 窓は枠の数で決める (丸1つと点 slots-1 個)。端で点が切れないよう、行の幅の余りは右に残す。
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
      // 入りきらない日の、最後から最初への戻り。窓の枠の並びは戻る前も後も同じなので、枠ごとに形を移す。
      // 右端の丸が縮んで点になり、左端の点が伸びて丸になる。列を消して出し直さない。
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

    // 今の人の丸は縮み、次の人の点が伸びて丸になる。
    double widthOf(int i) =>
        i == idx ? _lerp(pill, d, k) : (i == next ? _lerp(d, pill, k) : d);
    final position = idx + k;
    final scroll = ((position - center) * pitch).clamp(
      0.0,
      maxScroll.toDouble(),
    );
    // 端が今の人からどれだけ離れたか (0〜2)。流れる日だけ小さくする。
    // 流れは遠くへ離れていく表現なので、流れる前から離れていく。丸が真ん中の2つ前の枠から進むごとに左端が1段ずつ小さくなる。
    // 右も同じで、流れが止まった後、丸が右へ進むごとに右端が1段ずつ戻る。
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
      // 窓を出ていく点・入ってくる点は、窓の端の1枠外まで描く (端に留まって 0 まで縮む)。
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

/// 端から [slot] 枠目 (0 が端) の点の大きさ。[far] はその側の端が今の人から離れた段数 (0〜2)。
///
/// 大きさは 1・3/4・1/2 の3つだけ (それより細かい違いは見分けられない)。
/// 止まっているときはいつも端に向かって小さく、どの替わりでも1つの点は1段までしか変わらない。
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

/// 点の中心から窓の端までの距離 [edge] での大きさ。枠の間は連続につなぎ、端の枠より外は 0 まで縮む。
double _edgeScale(double edge, double far, double dot) {
  final pitch = dot * 2;
  final u = ((edge - dot / 2) / pitch).clamp(-1.0, 2.0);
  if (u < 0) return _slotScale(0, far) * (1 + u);
  final i = u.floor().clamp(0, 1);
  return _lerp(_slotScale(i, far), _slotScale(i + 1, far), u - i);
}
