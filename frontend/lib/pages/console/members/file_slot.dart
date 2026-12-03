import 'package:material_ui/material_ui.dart';

/// 読み込む CSV ファイルの入る枠。空なら点線、入っていれば M3 の outlined card と同じ実線で囲む。
/// ファイルを持ってきている間は、フォーカスと同じ太い線にして塗り、ここに落とせると示す。
/// ファイルが入っても枠は同じ1つで、線だけを点線から実線に移す
class FileSlot extends StatelessWidget {
  /// ファイルが入っているか
  final bool filled;

  /// ファイルを画面の上に持ってきている間
  final bool dragging;

  /// 枠の中身。余白は中身が持つ
  final Widget child;

  const FileSlot({
    super.key,
    required this.filled,
    required this.dragging,
    required this.child,
  });

  /// M3 のカードと同じ角の丸み
  static const _radius = 12.0;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    // 持ってきたときの線と塗りの変化は部品の状態の変化なので、M3 の短い時間と standard の easing で移す。
    // 点線から実線へは、中身の入れ替えと同じ時間で移す
    return TweenAnimationBuilder<double>(
      tween: Tween(end: filled ? 1 : 0),
      duration: Durations.medium2,
      curve: Easing.standard,
      builder: (context, filled, child) => TweenAnimationBuilder<double>(
        tween: Tween(end: dragging ? 1 : 0),
        duration: Durations.short4,
        curve: Easing.standard,
        builder: (context, dragging, child) => CustomPaint(
          painter: _Border(
            resting: colorScheme.outlineVariant,
            active: colorScheme.primary,
            filled: filled,
            dragging: dragging,
          ),
          child: child,
        ),
        child: child,
      ),
      child: child,
    );
  }
}

class _Border extends CustomPainter {
  final Color resting;
  final Color active;

  /// 入っている度合い。0 で点線、1 で実線
  final double filled;

  /// 持ってきている度合い。0 で普段の線、1 で太い線と塗り
  final double dragging;

  const _Border({
    required this.resting,
    required this.active,
    required this.filled,
    required this.dragging,
  });

  @override
  void paint(Canvas canvas, Size size) {
    RRect rect(double width) => RRect.fromRectAndRadius(
      // 線の太さの半分だけ内側に描き、自分の大きさの外にはみ出さない
      (Offset.zero & size).deflate(width / 2),
      const Radius.circular(FileSlot._radius),
    );

    final t = dragging;
    if (t > 0) {
      canvas.drawRRect(
        rect(0),
        Paint()..color = active.withValues(alpha: 0.08 * t),
      );
    }
    Paint line(double alpha, double width) => Paint()
      ..color = resting.withValues(alpha: resting.a * alpha)
      ..strokeWidth = width
      ..style = PaintingStyle.stroke;
    if (t < 1 && filled < 1) {
      final paint = line((1 - t) * (1 - filled), 1);
      const dash = 6.0, gap = 4.0;
      for (final metric in (Path()..addRRect(rect(1))).computeMetrics()) {
        for (var d = 0.0; d < metric.length; d += dash + gap) {
          canvas.drawPath(metric.extractPath(d, d + dash), paint);
        }
      }
    }
    if (t < 1 && filled > 0) {
      canvas.drawRRect(rect(1), line((1 - t) * filled, 1));
    }
    if (t > 0) {
      canvas.drawRRect(
        rect(2),
        Paint()
          ..color = active.withValues(alpha: t)
          ..strokeWidth = 2
          ..style = PaintingStyle.stroke,
      );
    }
  }

  @override
  bool shouldRepaint(_Border old) =>
      old.resting != resting ||
      old.active != active ||
      old.filled != filled ||
      old.dragging != dragging;
}
