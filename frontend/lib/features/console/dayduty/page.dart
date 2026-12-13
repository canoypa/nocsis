import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/notice_text.dart';
import 'package:nocsis/components/page_body.dart';
import 'package:nocsis/components/problem_notice.dart';
import 'package:nocsis/components/segmented_list.dart';
import 'package:nocsis/components/skeleton.dart';
import 'package:nocsis/core/dialog.dart';
import 'package:nocsis/core/in_app_navigation.dart';
import 'package:nocsis/features/console/dayduty/day_sheet.dart';
import 'package:nocsis/features/console/dayduty/schedule_provider.dart';
import 'package:nocsis/features/console/members/members_provider.dart';
import 'package:nocsis/generated/api_client/api.swagger.dart';
import 'package:nocsis/providers/current_group_id.dart';
import 'package:nocsis/providers/me.dart';
import 'package:nocsis/routes/router.dart';
import 'package:riverpod_annotation/experimental/scope.dart';

@Dependencies([currentGroupId])
class ConsoleDayDutyPage extends ConsumerWidget {
  const ConsoleDayDutyPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groupId = ref.watch(currentGroupIdProvider);
    final start = ref.watch(scheduleStartProvider);
    final schedule = ref.watch(scheduleProvider(groupId));
    final students = ref.watch(membersProvider(groupId));

    // 設定の画面の URL を開けない相手には、入口を出さない
    final canUpdate = watchGrantedPermissions(
      ref,
      groupId,
    ).contains(Permission.groupUpdate);

    return PageBody(
      title: '日直',
      description: '生徒を出席番号の順に毎日選び、教室ディスプレイと Slack で知らせます。',
      children: [
        if (canUpdate)
          PageSection(
            title: '設定',
            children: [
              SegmentedList(
                children: [
                  ListTile(
                    leading: const Icon(Symbols.event_available),
                    title: const Text('日直のない日'),
                    subtitle: const Text('土日など、日直を置かない日を決めます。'),
                    trailing: const Icon(Symbols.chevron_right),
                    onTap: () => context.go(
                      DaydutyNoDutyDaysPageRoute(groupId).location,
                      extra: openedInApp,
                    ),
                  ),
                  ListTile(
                    leading: const Icon(Symbols.event_busy),
                    title: const Text('生徒ごとの除外日'),
                    subtitle: const Text('生徒ごとに、日直に選ばない日を決めます。'),
                    trailing: const Icon(Symbols.chevron_right),
                    onTap: () => context.go(
                      DaydutyExclusionsPageRoute(groupId).location,
                      extra: openedInApp,
                    ),
                  ),
                ],
              ),
            ],
          ),
        PageSection(
          title: '予定',
          children: [
            switch ((schedule, students)) {
              (AsyncValue(hasError: true, hasValue: false), _) ||
              (
                _,
                AsyncValue(hasError: true, hasValue: false),
              ) => const NoticeText(unexpectedProblemMessage),
              (_, AsyncValue(value: [])) => const NoticeText(
                '日直を決めるには、メンバーに生徒を追加してください。',
              ),
              (AsyncValue(:final value), _) => _Schedule(
                groupId: groupId,
                today: start,
                dates: scheduleDates(start),
                days: value,
              ),
            },
          ],
        ),
      ],
    );
  }
}

/// 日付ごとに、その日の日直を並べる。読み込む前は日付だけ出す
class _Schedule extends StatelessWidget {
  final String groupId;
  final DateTime today;
  final List<DateTime> dates;

  /// まだ読み込んでいなければ null
  final List<DaydutyDays$Days$Item>? days;

  const _Schedule({
    required this.groupId,
    required this.today,
    required this.dates,
    required this.days,
  });

  @override
  Widget build(BuildContext context) {
    final days = this.days;
    final byDate = days == null
        ? null
        : {for (final day in days) dateOnly(day.date): day};

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        for (final date in dates)
          _Day(
            groupId: groupId,
            date: date,
            isToday: date == today,
            loaded: byDate != null,
            day: byDate?[date],
          ),
      ],
    );
  }
}

/// 1日分。日付と、その日の日直の帯。日直のいない日は帯を出さない。帯を押すと、その日の日直を変えるシートを開く
class _Day extends StatelessWidget {
  final String groupId;
  final DateTime date;
  final bool isToday;
  final bool loaded;
  final DaydutyDays$Days$Item? day;

  const _Day({
    required this.groupId,
    required this.date,
    required this.isToday,
    required this.loaded,
    required this.day,
  });

  @override
  Widget build(BuildContext context) {
    final members = day?.members ?? const [];

    return Row(
      spacing: 16,
      children: [
        _Date(date: date, isToday: isToday),
        Expanded(
          child: switch ((loaded, members)) {
            (false, _) => const Skeleton(
              child: _Band(child: SkeletonBlock(width: 96, height: 16)),
            ),
            (true, []) => const SizedBox(height: _Band.minHeight),
            _ => _Band(
              // 開いたまま日付が変わると、先頭の日はもう変えられない
              onTap: day?.editable == true
                  ? () => showHistoryBottomSheet(
                      context,
                      builder: (_) => DaySheet(groupId: groupId, date: date),
                    )
                  : null,
              child: Text(members.map((m) => m.name).join('、')),
            ),
          },
        ),
      ],
    );
  }
}

/// 日付と曜日。今日は塗る
class _Date extends StatelessWidget {
  static const _weekdays = ['月', '火', '水', '木', '金', '土', '日'];

  final DateTime date;
  final bool isToday;

  const _Date({required this.date, required this.isToday});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final color = isToday ? colors.onPrimary : colors.onSurface;

    return Container(
      constraints: const BoxConstraints(minWidth: 48),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      decoration: BoxDecoration(
        color: isToday ? colors.primary : null,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '${date.month}/${date.day}',
            style: theme.textTheme.labelLarge?.copyWith(color: color),
          ),
          Text(
            _weekdays[date.weekday - 1],
            style: theme.textTheme.labelSmall?.copyWith(
              color: isToday ? colors.onPrimary : colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// その日の日直を載せる帯。押せるときは、押すと開くことを › で示す
class _Band extends StatelessWidget {
  static const minHeight = 48.0;

  final Widget child;
  final VoidCallback? onTap;

  const _Band({required this.child, this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final onTap = this.onTap;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
    );

    // 押せる帯は Filled card と同じ色にし、押せない帯 (読み込み中) と見分ける
    return Material(
      color: onTap == null
          ? colors.surfaceContainer
          : colors.surfaceContainerHighest,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: minHeight),
          alignment: Alignment.centerLeft,
          padding: EdgeInsets.only(
            left: 16,
            right: onTap == null ? 16 : 8,
            top: 8,
            bottom: 8,
          ),
          child: DefaultTextStyle.merge(
            style: theme.textTheme.bodyLarge,
            child: onTap == null
                ? child
                : Row(
                    spacing: 16,
                    children: [
                      Expanded(child: child),
                      Icon(Symbols.chevron_right, color: colors.onSurface),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
