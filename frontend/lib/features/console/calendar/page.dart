import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/notice_text.dart';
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
    final checked = calendars.isLoading ? null : calendars.value;

    return PageBody(
      title: 'カレンダー',
      description: '授業とイベントを管理します。',
      children: [
        PageSection(
          title: 'Google カレンダー',
          children: [
            const Text('授業とイベントの Google カレンダーを設定すると、教室の画面とホームに表示できます。'),
            if (calendars case AsyncValue(hasError: true, hasValue: false))
              const NoticeText('カレンダーの設定を読み込めませんでした。')
            else
              SegmentedList(
                children: [
                  for (final kind in CalendarKind.values)
                    _CalendarItem(
                      kind: kind,
                      calendar: calendars.value == null
                          ? null
                          : kind.of(calendars.value!),
                      checking: checked == null,
                      onTap: () => context.go(
                        ConsoleCalendarIdPageRoute(groupId, kind).location,
                        extra: openedInApp,
                      ),
                    ),
                ],
              ),
          ],
        ),
      ],
    );
  }
}

/// 読むカレンダー。押すと ID を変える画面へ進む
class _CalendarItem extends StatelessWidget {
  final CalendarKind kind;

  /// 読み込みが終わるまでは null
  final GroupCalendar? calendar;

  final bool checking;
  final VoidCallback onTap;

  const _CalendarItem({
    required this.kind,
    required this.calendar,
    required this.checking,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final calendar = this.calendar;
    final colorScheme = Theme.of(context).colorScheme;

    return ListTile(
      leading: const Icon(Symbols.calendar_month),
      title: Text('${kind.label}のカレンダー'),
      subtitle: switch (calendar) {
        null => const Align(
          alignment: AlignmentDirectional.centerStart,
          child: Skeleton(child: SkeletonBlock(width: 280)),
        ),
        GroupCalendar(readable: false) when !checking => Text(
          'サービスアカウントに共有されていません',
          style: TextStyle(color: colorScheme.error),
        ),
        _ => Text(calendar.calendarId),
      },
      trailing: checking
          ? const SizedBox.square(
              dimension: 20,
              child: Padding(
                padding: EdgeInsets.all(2),
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          : const Icon(Symbols.chevron_right),
      onTap: calendar == null ? null : onTap,
    );
  }
}
