import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/action_row.dart';
import 'package:nocsis/components/notice_text.dart';
import 'package:nocsis/components/problem_notice.dart';
import 'package:nocsis/core/window_size_class.dart';
import 'package:nocsis/components/page_body.dart';
import 'package:nocsis/components/segmented_list.dart';
import 'package:nocsis/components/skeleton.dart';
import 'package:nocsis/core/in_app_navigation.dart';
import 'package:nocsis/features/console/calendar/calendar_kind.dart';
import 'package:nocsis/features/console/calendar/group_calendars_provider.dart';
import 'package:nocsis/generated/api_client/api.swagger.dart';
import 'package:nocsis/providers/current_group_id.dart';
import 'package:nocsis/routes/router.dart';
import 'package:riverpod_annotation/experimental/scope.dart';

@Dependencies([currentGroupId])
class ConsoleCalendarPage extends ConsumerStatefulWidget {
  const ConsoleCalendarPage({super.key});

  @override
  ConsumerState<ConsoleCalendarPage> createState() =>
      _ConsoleCalendarPageState();
}

class _ConsoleCalendarPageState extends ConsumerState<ConsoleCalendarPage> {
  // 共有は Google カレンダーのタブでするので、このタブへ戻ってきたら読めるかを確かめ直す
  late final _lifecycle = AppLifecycleListener(
    onResume: () => ref.invalidate(
      groupCalendarsProvider(ref.read(currentGroupIdProvider)),
    ),
  );

  @override
  void initState() {
    super.initState();
    _lifecycle;
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final groupId = ref.watch(currentGroupIdProvider);
    final calendars = ref.watch(groupCalendarsProvider(groupId));

    return PageBody(
      title: 'カレンダー',
      description: 'Google カレンダーから授業とイベントを読み、教室ディスプレイとホームに表示します。',
      children: [
        if (calendars case AsyncValue(hasError: true, hasValue: false))
          const NoticeText(unexpectedProblemMessage)
        else
          SegmentedList(
            children: [
              for (final kind in CalendarKind.values)
                _CalendarItem(
                  kind: kind,
                  calendar: calendars.value == null
                      ? null
                      : kind.of(calendars.value!),
                  onChange: () => context.go(
                    ConsoleCalendarIdPageRoute(groupId, kind).location,
                    extra: openedInApp,
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

/// 読むカレンダー。変更すると ID を変える画面へ進む
class _CalendarItem extends StatelessWidget {
  final CalendarKind kind;

  /// 読み込みが終わるまでは null
  final GroupCalendar? calendar;

  final VoidCallback onChange;

  const _CalendarItem({
    required this.kind,
    required this.calendar,
    required this.onChange,
  });

  @override
  Widget build(BuildContext context) {
    final calendar = this.calendar;
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.all(16),
      child: ActionRow(
        compact: context.windowSizeClass < .medium,
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 4,
          children: [
            Text('${kind.label}のカレンダー', style: theme.textTheme.titleMedium),
            switch (calendar) {
              null => const Skeleton(child: SkeletonBlock(width: 280)),
              GroupCalendar(readable: false) => Text(
                'サービスアカウントに共有されていません',
                style: TextStyle(color: theme.colorScheme.error),
              ),
              _ => Text(calendar.calendarId),
            },
          ],
        ),
        action: TextButton(
          onPressed: calendar == null ? null : onChange,
          child: const Text('変更する'),
        ),
      ),
    );
  }
}
