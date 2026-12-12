import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/panes.dart';
import 'package:nocsis/components/empty_state.dart';
import 'package:nocsis/components/notice_text.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nocsis/components/problem_notice.dart';
import 'package:nocsis/features/personal/schedule_list.dart';
import 'package:nocsis/features/personal/home/class_list.dart';
import 'package:nocsis/features/personal/home/event_list.dart';
import 'package:nocsis/features/personal/home/day_schedules_provider.dart';
import 'package:nocsis/providers/current_group_id.dart';
import 'package:riverpod_annotation/experimental/scope.dart';

@Dependencies([currentGroupId])
class DaySchedule extends ConsumerWidget {
  final int epochDay;

  const DaySchedule({super.key, required this.epochDay});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groupId = ref.watch(currentGroupIdProvider);
    final snapshot = ref.watch(daySchedulesProvider(groupId, epochDay));

    return snapshot.when(
      data: (data) {
        if (data.classes.items.isEmpty && data.events.items.isEmpty) {
          return const EmptyState(
            icon: Symbols.event_available,
            text: '予定はありません。',
          );
        }

        return Padding(
          padding: _padding(context),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 24,
            children: [
              if (data.classes.items.isNotEmpty)
                ClassListView(items: data.classes.items),
              if (data.events.items.isNotEmpty)
                EventListView(items: data.events.items),
            ],
          ),
        );
      },
      loading: () {
        return Padding(
          padding: _padding(context),
          child: const ScheduleListSkeleton(),
        );
      },
      error: (error, stackTrace) {
        return Center(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: paneMargin(context)),
            child: const NoticeText(
              unexpectedProblemMessage,
              textAlign: TextAlign.center,
            ),
          ),
        );
      },
    );
  }
}

EdgeInsets _padding(BuildContext context) {
  final spacing = paneMargin(context);
  return EdgeInsets.fromLTRB(spacing, 0, spacing, 24);
}
