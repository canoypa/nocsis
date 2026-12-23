import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/skeleton.dart';

/// 読み込み中の、日付と帯の並び。どの日付が何行目に来るかは読むまで決まらないので、日付も灰色にする
class ScheduleSkeleton extends StatelessWidget {
  final int rows;

  const ScheduleSkeleton({super.key, required this.rows});

  @override
  Widget build(BuildContext context) {
    return Skeleton(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [for (var i = 0; i < rows; i++) const _Row()],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row();

  @override
  Widget build(BuildContext context) {
    return Row(
      spacing: 16,
      children: [
        const SizedBox(
          width: 48,
          child: Column(
            spacing: 6,
            children: [
              SkeletonBlock(width: 36),
              SkeletonBlock(width: 14, height: 10),
            ],
          ),
        ),
        Expanded(
          child: Container(
            height: 48,
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const SkeletonBlock(width: 96, height: 16),
          ),
        ),
      ],
    );
  }
}
