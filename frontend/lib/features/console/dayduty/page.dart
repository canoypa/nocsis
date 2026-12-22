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
import 'package:nocsis/features/console/dayduty/day_events.dart';
import 'package:nocsis/features/console/dayduty/day_sheet.dart';
import 'package:nocsis/features/console/dayduty/schedule_provider.dart';
import 'package:nocsis/features/console/dayduty/undo_problem_provider.dart';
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
      problem: ref.watch(daydutyUndoProblemProvider(groupId))
          ? unexpectedProblemMessage
          : null,
      title: '日直',
      description: '生徒を出席番号の順に毎日選び、教室ディスプレイと Slack で知らせます。',
      children: [
        if (canUpdate)
          PageSection(
            title: '設定',
            children: [
              SegmentedList(
                children: [
                  // 別の画面を開く行は、M3 のリストの項目として行全体を押す
                  ListTile(
                    leading: const Icon(Symbols.calendar_today),
                    title: const Text('日直のない日'),
                    subtitle: const Text('土日など、誰も日直に選ばない日を決めます。'),
                    onTap: () => context.go(
                      DaydutyNoDutyDaysPageRoute(groupId).location,
                      extra: openedInApp,
                    ),
                  ),
                  ListTile(
                    leading: const Icon(Symbols.perm_contact_calendar),
                    title: const Text('日直をしない日'),
                    subtitle: const Text('部活の大会など、生徒ごとに日直をしない日を決めます。'),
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
                canUpdate: canUpdate,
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

  /// 日直を変えられる人か。変えられなければ、帯を押せない
  final bool canUpdate;
  final DateTime today;
  final List<DateTime> dates;

  /// まだ読み込んでいなければ null
  final List<DaydutyDays$Days$Item>? days;

  const _Schedule({
    required this.groupId,
    required this.canUpdate,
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
            canUpdate: canUpdate,
            date: date,
            isToday: date == today,
            loaded: byDate != null,
            day: byDate?[date],
          ),
      ],
    );
  }
}

/// 1日分。日付と、その日の日直の帯。帯の2行目には、その日の変更の最初の1つと残りの件数を出す。
/// 日直のない日は縁だけの帯にする。帯を押すと、その日に何があったかと、日直を変える操作のシートを開く
class _Day extends StatelessWidget {
  final String groupId;
  final bool canUpdate;
  final DateTime date;
  final bool isToday;
  final bool loaded;
  final DaydutyDays$Days$Item? day;

  const _Day({
    required this.groupId,
    required this.canUpdate,
    required this.date,
    required this.isToday,
    required this.loaded,
    required this.day,
  });

  Future<void> _openSheet(BuildContext context) async {
    String? next;
    await showHistoryBottomSheet(
      context,
      builder: (_) => DaySheet(
        groupId: groupId,
        date: date,
        onOpen: (location) => next = location,
      ),
    );
    // シートの履歴を戻し終えてから開く。シートの上には画面を積まない
    if (next case final location? when context.mounted) {
      context.go(location, extra: openedInApp);
    }
  }

  @override
  Widget build(BuildContext context) {
    final day = this.day;
    final members = day?.members ?? const [];
    // 開いたまま日付が変わると、先頭の日はもう変えられない
    final onTap = canUpdate && day?.editable == true
        ? () => _openSheet(context)
        : null;

    return Row(
      spacing: 16,
      children: [
        _Date(date: date, isToday: isToday),
        Expanded(
          child: switch ((loaded, day)) {
            (false, _) => const Skeleton(
              child: _Band(child: SkeletonBlock(width: 96, height: 16)),
            ),
            (true, null) => const SizedBox(height: _Band.minHeight),
            (true, _?) when members.isEmpty => _Band(
              outlined: true,
              onTap: onTap,
              child: Text(
                '日直なし',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            (true, final day?) => _Band(
              onTap: onTap,
              child: _Names(
                names: members.map((m) => m.name).join('、'),
                changes: dayChangesText(day.events),
              ),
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

/// 帯の中身。日直の名前と、変更があればその日の変更
class _Names extends StatelessWidget {
  final String names;
  final String? changes;

  const _Names({required this.names, required this.changes});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final changes = this.changes;
    if (changes == null) return Text(names);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(names),
        Text(
          changes,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

/// その日の日直を載せる帯。日直のない日は縁だけにする。押せる帯の末尾には ⋮ を置き、
/// 押すとその場にシートが開く (先の画面へは進まない) ことを示す
class _Band extends StatelessWidget {
  static const minHeight = 48.0;

  final Widget child;
  final VoidCallback? onTap;
  final bool outlined;

  const _Band({required this.child, this.onTap, this.outlined = false});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final onTap = this.onTap;
    final radius = BorderRadius.circular(12);

    // 押せる帯は Filled card と同じ色にし、押せない帯 (読み込み中) と見分ける
    return Material(
      color: outlined
          ? colors.surface
          : onTap == null
          ? colors.surfaceContainer
          : colors.surfaceContainerHighest,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: outlined
            ? BorderSide(color: colors.outlineVariant)
            : BorderSide.none,
      ),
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
                      Icon(Symbols.more_vert, color: colors.onSurfaceVariant),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
