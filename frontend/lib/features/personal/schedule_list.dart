import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/segmented_list.dart';
import 'package:nocsis/components/skeleton.dart';

/// 見出しと、その下の予定の一覧
class ScheduleList extends StatelessWidget {
  final Widget heading;
  final List<Widget> children;

  const ScheduleList({
    super.key,
    required this.heading,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        DefaultTextStyle.merge(
          style: Theme.of(context).textTheme.titleMedium,
          child: heading,
        ),
        SegmentedList(children: children),
      ],
    );
  }
}

/// 読み込み中の [ScheduleList]。中身の数は分からないので 3 行出す
class ScheduleListSkeleton extends StatelessWidget {
  const ScheduleListSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return Skeleton(
      child: ScheduleList(
        heading: const Align(
          alignment: Alignment.centerLeft,
          child: SkeletonBlock(width: 48, height: 16),
        ),
        children: [
          for (final width in [80.0, 64.0, 72.0])
            ListTile(
              title: Align(
                alignment: Alignment.centerLeft,
                child: SkeletonBlock(width: width, height: 16),
              ),
              subtitle: const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: SkeletonBlock(width: 140),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
