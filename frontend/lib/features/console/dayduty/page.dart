import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/notice_text.dart';
import 'package:nocsis/components/page_body.dart';
import 'package:nocsis/components/problem_notice.dart';
import 'package:nocsis/components/skeleton.dart';
import 'package:nocsis/features/console/dayduty/schedule_provider.dart';
import 'package:nocsis/features/console/members/members_provider.dart';
import 'package:nocsis/generated/api_client/api.swagger.dart';
import 'package:nocsis/providers/current_group_id.dart';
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

    return PageBody(
      title: '日直',
      description: '生徒を出席番号の順に毎日選び、教室ディスプレイと Slack で知らせます。',
      children: [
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
  final DateTime today;
  final List<DateTime> dates;

  /// まだ読み込んでいなければ null
  final List<DaydutyDays$Days$Item>? days;

  const _Schedule({
    required this.today,
    required this.dates,
    required this.days,
  });

  @override
  Widget build(BuildContext context) {
    final days = this.days;
    final members = days == null
        ? null
        : {
            for (final day in days)
              DateTime(day.date.year, day.date.month, day.date.day): [
                for (final member in day.members) member.name,
              ],
          };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        for (final date in dates)
          _Day(
            date: date,
            isToday: date == today,
            members: members == null ? null : members[date] ?? const [],
          ),
      ],
    );
  }
}

/// 1日分。日付と、その日の日直の帯。日直のいない日は帯を出さない
class _Day extends StatelessWidget {
  final DateTime date;
  final bool isToday;

  /// まだ読み込んでいなければ null
  final List<String>? members;

  const _Day({
    required this.date,
    required this.isToday,
    required this.members,
  });

  @override
  Widget build(BuildContext context) {
    final members = this.members;

    return Row(
      spacing: 16,
      children: [
        _Date(date: date, isToday: isToday),
        Expanded(
          child: switch (members) {
            null => const Skeleton(
              child: _Band(child: SkeletonBlock(width: 96, height: 16)),
            ),
            [] => const SizedBox(height: _Band.minHeight),
            _ => _Band(child: Text(members.join('、'))),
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

/// その日の日直を載せる帯
class _Band extends StatelessWidget {
  static const minHeight = 48.0;

  final Widget child;

  const _Band({required this.child});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      constraints: const BoxConstraints(minHeight: minHeight),
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: DefaultTextStyle.merge(
        style: theme.textTheme.bodyLarge,
        child: child,
      ),
    );
  }
}
