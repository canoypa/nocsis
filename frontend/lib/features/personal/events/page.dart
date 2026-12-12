import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/panes.dart';
import 'package:nocsis/components/empty_state.dart';
import 'package:nocsis/components/notice_text.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:nocsis/components/problem_notice.dart';
import 'package:nocsis/features/personal/schedule_list.dart';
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

        final spacing = paneMargin(context);

        return ListView.separated(
          padding: EdgeInsets.only(
            top: paneContentPadding(context).top,
            bottom: 24,
          ),
          itemCount: monthGroups.length,
          separatorBuilder: (_, _) => const SizedBox(height: 24),
          itemBuilder: (c, i) {
            final monthGroup = monthGroups[i];
            return Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 800),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: spacing),
                  child: ScheduleList(
                    heading: Text(_monthHeading(monthGroup.month)),
                    children: [
                      for (final event in monthGroup.items)
                        ListTile(
                          title: Text(event.title),
                          // TODO: 日を跨いだりする場合の表示に対応する
                          subtitle: Text(
                            DateFormat("M月d日").format(event.startDate),
                          ),
                        ),
                    ],
                  ),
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
              unexpectedProblemMessage,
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
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                paneMargin(context),
                paneContentPadding(context).top,
                paneMargin(context),
                24,
              ),
              child: const ScheduleListSkeleton(),
            ),
          ),
        );
      },
    );
  }
}
