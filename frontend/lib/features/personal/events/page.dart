import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/panes.dart';
import 'package:nocsis/components/empty_state.dart';
import 'package:nocsis/components/notice_text.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:nocsis/features/personal/basic_card.dart';
import 'package:nocsis/features/personal/events/events_provider.dart';
import 'package:nocsis/providers/current_group_id.dart';
import 'package:riverpod_annotation/experimental/scope.dart';
import 'package:nocsis/core/event_date.dart';

String _monthHeading(String yearMonth) {
  final month = DateTime.parse('$yearMonth-01');
  return month.year == DateTime.now().year
      ? DateFormat('M月').format(month)
      : DateFormat('yy年M月').format(month);
}

@Dependencies([currentGroupId])
class EventsView extends ConsumerWidget {
  const EventsView({super.key});

  @override
  Widget build(context, ref) {
    final groupId = ref.watch(currentGroupIdProvider);
    final snap = ref.watch(eventsProvider(groupId));

    return snap.when(
      data: (monthGroups) {
        if (monthGroups.isEmpty) {
          return const EmptyState(
            icon: Symbols.event_available,
            text: '予定はありません。',
          );
        }

        return ListView.builder(
          itemCount: monthGroups.length,
          itemBuilder: (c, i) {
            final monthGroup = monthGroups[i];
            return Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 800),
                child: Column(
                  children: [
                    ListTile(title: Text(_monthHeading(monthGroup.month))),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Column(
                        children: monthGroup.items.map((event) {
                          return BasicCard(
                            primary: Text(
                              event.title,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            // TODO: 日を跨いだりする場合の表示に対応する
                            secondary: Text(
                              DateFormat("M月d日").format(event.startDate),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
      error: (error, stackTrace) {
        return Center(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: paneMargin(context)),
            child: const NoticeText(
              '予定を読み込めませんでした。',
              textAlign: TextAlign.center,
            ),
          ),
        );
      },
      loading: () {
        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 800),
            child: const SingleChildScrollView(
              padding: EdgeInsets.symmetric(horizontal: 8),
              child: BasicCardListSkeleton(),
            ),
          ),
        );
      },
    );
  }
}
