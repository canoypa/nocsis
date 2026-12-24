import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/notice_text.dart';
import 'package:nocsis/components/page_body.dart';
import 'package:nocsis/components/problem_notice.dart';
import 'package:nocsis/components/subpage_scaffold.dart';
import 'package:nocsis/core/in_app_navigation.dart';
import 'package:nocsis/core/page_operation.dart';
import 'package:nocsis/features/console/dayduty/day_changes.dart';
import 'package:nocsis/features/console/dayduty/folded_days_text.dart';
import 'package:nocsis/features/console/dayduty/schedule_date.dart';
import 'package:nocsis/features/console/dayduty/schedule_provider.dart';
import 'package:nocsis/features/console/dayduty/schedule_skeleton.dart';
import 'package:nocsis/generated/api_client/api.swagger.dart';
import 'package:nocsis/providers/current_group_id.dart';
import 'package:nocsis/routes/router.dart';
import 'package:riverpod_annotation/experimental/scope.dart';

/// [date] の日直と順番を入れ替える人を、予定の日付と帯で選ぶ画面。
///
/// 人を押すとすぐ送り、成功すれば日直の画面へ戻って、取り消せる SnackBar を出す。元に戻せるので確認は求めない。
/// [date] が null なら、開けない日として知らせる
@Dependencies([currentGroupId])
class DaydutySwapPage extends ConsumerStatefulWidget {
  final DateTime? date;

  const DaydutySwapPage({super.key, required this.date});

  @override
  ConsumerState<DaydutySwapPage> createState() => _DaydutySwapPageState();
}

class _DaydutySwapPageState extends ConsumerState<DaydutySwapPage> {
  /// 送っている入れ替えの相手と、選んだときの予定。送り終えると予定が読み直され、入れ替わった後の名前が
  /// 戻っていく画面に出てしまうので、画面を離れるまで選んだときの予定を見せる
  ({ScheduleDay partner, List<ScheduleRow> rows})? _sending;

  void _back(String groupId) => leaveToParent(
    context,
    goParent: () => ConsoleDayDutyPageRoute(groupId).go(context),
  );

  Future<void> _swap({
    required DateTime date,
    required DaydutySchedule$Rows$Item$Days$Item$Members$Item member,
    required ScheduleDay partnerDay,
    required List<ScheduleRow> rows,
  }) async {
    // 描き直すまでは、続けて押したことがまだ届く
    if (_sending != null) return;
    final partner = partnerDay.members.first;
    setState(() => _sending = (partner: partnerDay, rows: rows));
    final groupId = ref.read(currentGroupIdProvider);
    // SnackBar の「取り消す」は画面を離れた後に押す。画面の ProviderScope は離れると破棄されるので、
    // アプリの container を使う
    final container = ProviderScope.containerOf(
      Navigator.of(context, rootNavigator: true).context,
      listen: false,
    );
    final messenger = ScaffoldMessenger.of(context);
    DaydutyRecord? record;
    final outcome = await runPageOperationOutcome(context, () async {
      var blocked = false;
      final response = await sendDaydutyChange(
        container,
        groupId,
        (client) => client.apiV1GroupsGroupIdDaydutySwapsPost(
          groupId: groupId,
          body: DaydutySwapCreateJson(
            date: date,
            member: member.id,
            partner: DaydutySwapCreateJson$Partner(
              date: partnerDay.date,
              member: partner.id,
            ),
          ),
        ),
        expected: const {409, 422},
        onRejected: (status) => blocked = status == 422,
      );
      record = response?.body;
      if (response != null) return .succeeded;
      return blocked ? .rejected : .failed;
    });
    if (!mounted) return;
    if (outcome != .succeeded) {
      setState(() => _sending = null);
      if (outcome == .rejected) {
        PageBody.showProblem(
          context,
          message: '入れ替えると、日直をしない日に当たる人がいます。ほかの人を選択してください。',
        );
      }
      return;
    }
    if (!isLeavingPage(context)) _back(groupId);
    final id = record?.id;
    showDaydutySnackBar(
      messenger,
      '${member.name}と${partner.name}の順番を入れ替えました',
      undo: id == null
          ? null
          : undoWith(container, groupId, deleteDaydutyRecord(groupId, id)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final groupId = ref.watch(currentGroupIdProvider);
    final today = ref.watch(scheduleStartProvider);
    final schedule = ref.watch(scheduleProvider(groupId));
    final sending = _sending;
    final rows = sending?.rows ?? schedule.value;
    final date = widget.date;
    final source = rows == null || date == null ? null : dayOf(rows, date);
    final member = source != null && source.editable
        ? source.members.firstOrNull
        : null;
    final missing =
        date == null || (rows == null ? schedule.hasError : member == null);

    return SubpageScaffold(
      onBack: () => _back(groupId),
      child: PageBody(
        title: '順番の入れ替え',
        description: missing
            ? null
            : '${monthDayWeekday(date)}の${member?.name ?? '日直'}と順番を入れ替える人を選択してください。',
        children: [
          if (missing)
            const NoticeText(unexpectedProblemMessage)
          else if (rows == null || member == null)
            const ScheduleSkeleton(rows: scheduleDays)
          else
            _Candidates(
              today: today,
              rows: rows,
              source: date,
              sourceMemberId: member.id,
              selected: sending?.partner,
              onSelected: sending != null
                  ? null
                  : (day) => _swap(
                      date: date,
                      member: member,
                      partnerDay: day,
                      rows: rows,
                    ),
            ),
        ],
      ),
    );
  }
}

/// 予定と同じ日付と帯で、入れ替える相手の日を1つ選ぶ。元の日と、同じ人が務める日は選べない
class _Candidates extends StatelessWidget {
  final DateTime today;
  final List<ScheduleRow> rows;
  final DateTime source;
  final String sourceMemberId;
  final ScheduleDay? selected;
  final ValueChanged<ScheduleDay>? onSelected;

  const _Candidates({
    required this.today,
    required this.rows,
    required this.source,
    required this.sourceMemberId,
    required this.selected,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        for (final row in rows)
          if (row.isFolded)
            Container(
              constraints: const BoxConstraints(minHeight: 48),
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.all(4),
              child: FoldedDaysText(row),
            )
          else
            Row(
              spacing: 16,
              children: [
                ScheduleDate(
                  date: row.firstDate,
                  isToday: row.firstDate == today,
                ),
                Expanded(child: _candidate(row.firstDate, row.days.single)),
              ],
            ),
      ],
    );
  }

  Widget _candidate(DateTime date, ScheduleDay day) {
    if (day.members.isEmpty) return const SizedBox(height: 48);
    final onSelected = this.onSelected;
    final selectable =
        date != source &&
        day.members.first.id != sourceMemberId &&
        day.editable;
    return _Candidate(
      name: day.members.map((m) => m.name).join('、'),
      selected: selected?.date == day.date,
      onTap: selectable && onSelected != null ? () => onSelected(day) : null,
    );
  }
}

class _Candidate extends StatelessWidget {
  final String name;
  final bool selected;

  /// null なら選べない
  final VoidCallback? onTap;

  const _Candidate({
    required this.name,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Semantics(
      button: true,
      enabled: onTap != null,
      selected: selected,
      child: Opacity(
        // M3 の無効の状態は 38%
        opacity: selected || onTap != null ? 1 : 0.38,
        child: Material(
          color: selected
              ? colors.secondaryContainer
              : colors.surfaceContainerHighest,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Text(name, style: theme.textTheme.bodyLarge),
            ),
          ),
        ),
      ),
    );
  }
}
