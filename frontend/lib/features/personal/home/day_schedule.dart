import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nocsis/features/personal/basic_card.dart';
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
          return const Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [Icon(Symbols.event_available), Text("予定なし")],
            ),
          );
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (data.classes.items.isNotEmpty)
              ClassListView(items: data.classes.items),
            if (data.events.items.isNotEmpty)
              EventListView(items: data.events.items),
          ],
        );
      },
      loading: () {
        return const Padding(
          padding: EdgeInsets.symmetric(horizontal: 8),
          child: BasicCardListSkeleton(),
        );
      },
      error: (error, stackTrace) {
        return const Center(child: Text('Something went wrong'));
      },
    );
  }
}
