import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/notice_text.dart';
import 'package:nocsis/components/page_body.dart';
import 'package:nocsis/components/problem_notice.dart';
import 'package:nocsis/components/segmented_list.dart';
import 'package:nocsis/core/dialog.dart';
import 'package:nocsis/core/in_app_navigation.dart';
import 'package:nocsis/features/console/dayduty/day_events.dart';
import 'package:nocsis/features/console/dayduty/day_sheet.dart';
import 'package:nocsis/features/console/dayduty/folded_days_text.dart';
import 'package:nocsis/features/console/dayduty/schedule_date.dart';
import 'package:nocsis/features/console/dayduty/schedule_provider.dart';
import 'package:nocsis/features/console/dayduty/schedule_skeleton.dart';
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
              (AsyncValue(:final value?), _) => _Schedule(
                groupId: groupId,
                canUpdate: canUpdate,
                today: start,
                rows: value,
              ),
              _ => const ScheduleSkeleton(rows: scheduleDays),
            },
          ],
        ),
      ],
    );
  }
}

/// 日付ごとに、その日の日直を並べる。長く続く日直のない日は1行に折り畳む
class _Schedule extends StatefulWidget {
  static const spacing = 8.0;

  final String groupId;

  /// 日直を変えられる人か。変えられなければ、帯を押せない
  final bool canUpdate;
  final DateTime today;
  final List<ScheduleRow> rows;

  const _Schedule({
    required this.groupId,
    required this.canUpdate,
    required this.today,
    required this.rows,
  });

  @override
  State<_Schedule> createState() => _ScheduleState();
}

class _ScheduleState extends State<_Schedule> {
  /// 折り畳んだ行を開いて見せている日。途中に日直を追加して行が2つに分かれても開いたままにするため、
  /// 行ではなく日で覚える
  final _opened = <DateTime>{};

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: _Schedule.spacing,
      children: [for (final row in widget.rows) _row(row)],
    );
  }

  Widget _day(DateTime date, ScheduleDay day) => _Day(
    date: date,
    isToday: date == widget.today,
    day: day,
    // 開いたまま日付が変わると、先頭の日はもう変えられない
    onTap: widget.canUpdate && day.editable ? () => _openSheet(date) : null,
  );

  // 開いている間に予定を読み直すと、押した行はなくなることがある。閉じた後に別の画面を開けるよう、
  // 行ではなく予定の側で開く
  Future<void> _openSheet(DateTime date) async {
    String? next;
    await showHistoryBottomSheet(
      // シートから開く画面と同じ Navigator に載せないと、閉じていくシートの下に画面が出る
      groupNavigatorKey.currentContext!,
      builder: (_) => DaySheet(
        groupId: widget.groupId,
        date: date,
        onOpen: (location) => next = location,
      ),
    );
    // シートの履歴を戻し終えてから開く。シートの上には画面を積まない
    if (next case final location? when mounted) {
      context.go(location, extra: openedInApp);
    }
  }

  Widget _row(ScheduleRow row) {
    if (!row.isFolded) return _day(row.firstDate, row.days.single);

    final dates = [for (final day in row.days) dateOnly(day.date)];
    final opened = dates.any(_opened.contains);
    return _FoldedDays(
      // 動かすのは押したときだけ。予定を読み直して行の範囲が変わったら、前の開き具合を引き継がずに作り直す
      key: ValueKey((dates.first, dates.last)),
      row: row,
      opened: opened,
      onTap: () => setState(
        () => opened ? _opened.removeAll(dates) : _opened.addAll(dates),
      ),
      children: [for (final (i, day) in row.days.indexed) _day(dates[i], day)],
    );
  }
}

/// 折り畳んだ日直のない日の1行。押すと、中の日 [children] をすぐ下に1日ずつ出す
class _FoldedDays extends StatelessWidget {
  final ScheduleRow row;
  final bool opened;
  final VoidCallback onTap;
  final List<Widget> children;

  const _FoldedDays({
    super.key,
    required this.row,
    required this.opened,
    required this.onTap,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    // 広い範囲が動くので M3 の長めの 500ms にし、たたむ動きは短くする
    final duration = switch (opened) {
      _ when MediaQuery.disableAnimationsOf(context) => Duration.zero,
      true => Durations.long2,
      false => Durations.medium2,
    };

    return TweenAnimationBuilder<double>(
      tween: Tween(end: opened ? 1 : 0),
      duration: duration,
      // M3 が勧める emphasized は動き出しが急で、長い休みだと下の行が一瞬で画面の外へ出てしまう
      curve: Easing.legacy,
      builder: (context, openness, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(context, openness),
          // 中の日を上から順に見せ、下の行はその高さに沿って動かす
          if (openness > 0)
            ClipRect(
              child: Align(
                alignment: Alignment.topCenter,
                heightFactor: openness,
                child: Padding(
                  padding: const EdgeInsets.only(top: _Schedule.spacing),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: _Schedule.spacing,
                    children: children,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _header(BuildContext context, double openness) {
    return Semantics(
      button: true,
      expanded: opened,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          constraints: const BoxConstraints(minHeight: _Band.minHeight),
          // 左は日付の列の文字に、右は帯の末尾のアイコンにそろえる
          padding: const EdgeInsets.fromLTRB(4, 4, 8, 4),
          child: Row(
            spacing: 16,
            children: [
              Expanded(child: FoldedDaysText(row)),
              Transform.rotate(
                angle: openness * pi,
                child: Icon(
                  Symbols.expand_more,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 1日分。日付と、その日の日直の帯。帯の2行目には、その日の変更の最初の1つと残りの件数を出す。
/// 日直のない日は縁だけの帯にする。帯を押すと、その日に何があったかと、日直を変える操作のシートを開く
class _Day extends StatelessWidget {
  final DateTime date;
  final bool isToday;
  final ScheduleDay day;
  final VoidCallback? onTap;

  const _Day({
    required this.date,
    required this.isToday,
    required this.day,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final members = day.members;

    return Row(
      spacing: 16,
      children: [
        ScheduleDate(date: date, isToday: isToday),
        Expanded(
          child: members.isEmpty
              ? _Band(
                  outlined: true,
                  onTap: onTap,
                  child: Text(
                    noDutyText(day.events),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                )
              : _Band(
                  onTap: onTap,
                  child: _Names(
                    names: members.map((m) => m.name).join('、'),
                    changes: dayChangesText(day.events),
                  ),
                ),
        ),
      ],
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

/// その日の日直を載せる帯。日直のない日は縁だけにする。押せる帯の末尾の ⋮ は、押すとその場にシートが開く (先の画面へは進まない) ことを示す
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

    // 押せる帯は Filled card と同じ色にし、押せない帯と見分ける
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
