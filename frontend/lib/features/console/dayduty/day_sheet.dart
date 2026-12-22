import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/core/dialog.dart';
import 'package:nocsis/features/console/dayduty/day_events.dart';
import 'package:nocsis/features/console/dayduty/rules/rules_page.dart';
import 'package:nocsis/features/console/dayduty/rules/rules_provider.dart';
import 'package:nocsis/features/console/dayduty/schedule_provider.dart';
import 'package:nocsis/features/console/dayduty/skip_dialog.dart';
import 'package:nocsis/features/console/dayduty/undo_dialog.dart';
import 'package:nocsis/routes/router.dart';

/// 予定の1日を押して開くシート。その日に起きたことを番が来た順に縦に並べ、最後に日直を置く。
/// その下に、加えた変更と、その日の日直を変える操作を出す。
/// 中身は予定から読むので、変えて予定を読み直すと、開いたまま新しい日直になる。
/// 別の画面を開く行は、シートを閉じてから [onOpen] に開く URL を渡す
class DaySheet extends ConsumerWidget {
  final String groupId;
  final DateTime date;
  final ValueChanged<String> onOpen;

  const DaySheet({
    super.key,
    required this.groupId,
    required this.date,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final days = ref.watch(scheduleProvider(groupId)).value;
    final day = days == null ? null : dayOf(days, date);
    final rules = ref.watch(daydutyRulesProvider(groupId)).value;
    final members = day?.members ?? const [];
    final events = day?.events ?? const [];
    final change = day?.change;

    String? noDutyLabel(DayEvent event) {
      final rule = rules?.where((r) => r.id == event.rule?.id).firstOrNull;
      return rule == null ? event.rule?.summary : ruleLabel(rule);
    }

    void open(String location) {
      onOpen(location);
      closeDialog(context);
    }

    final rows = [
      for (final event in events)
        _TimelineRow(
          icon: dayEventIcon(event.kind),
          title: dayEventText(event, noDutyLabel: noDutyLabel(event)),
          subtitle: dayEventResultText(event),
          onTap: switch ((event.kind, event.rule?.id)) {
            (DayEventKind.unavailable, final ruleId?) => () => open(
              EditDaydutyExclusionPageRoute(groupId, ruleId).location,
            ),
            (DayEventKind.noDuty, final ruleId?) => () => open(
              EditDaydutyNoDutyDayPageRoute(groupId, ruleId).location,
            ),
            _ => null,
          },
        ),
      for (final member in members) _TimelineRow.duty(name: member.name),
    ];

    return SafeArea(
      minimum: const EdgeInsets.only(bottom: 16),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(
                monthDayWeekday(date),
                style: theme.textTheme.titleLarge,
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, row) in rows.indexed)
                    row.copyWith(first: i == 0, last: i == rows.length - 1),
                ],
              ),
            ),
            if (change != null) ...[
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Symbols.history),
                title: Text(
                  '${change.previousMembers.map((m) => m.name).join('、')} から変更しました',
                ),
                trailing: TextButton(
                  onPressed: () => showHistoryDialog(
                    context,
                    builder: (_) => UndoChangeDialog(
                      groupId: groupId,
                      date: date,
                      recordId: change.id,
                      previousNames: change.previousMembers
                          .map((m) => m.name)
                          .join('、'),
                    ),
                  ),
                  child: const Text('取り消す'),
                ),
              ),
            ],
            if (members.isNotEmpty) ...[
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: Text(
                  '日直を変える',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
              for (final member in members)
                ListTile(
                  leading: const Icon(Symbols.redo),
                  title: const Text('今回の番を飛ばす'),
                  subtitle: switch (member.nextDateIfSkipped) {
                    final next? => Text(
                      '${member.name} の次の番は ${monthDay(next)} になります',
                    ),
                    null => null,
                  },
                  onTap: () => showHistoryDialog(
                    context,
                    builder: (_) => SkipDialog(
                      groupId: groupId,
                      date: date,
                      memberId: member.id,
                      memberName: member.name,
                      nextDate: member.nextDateIfSkipped,
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 縦の線でつないだ1行。丸の中のアイコンは何が起きたか、塗った丸はその日の日直
class _TimelineRow extends StatelessWidget {
  static const _railWidth = 40.0;
  static const _circle = 32.0;

  /// 日直の行では null
  final IconData? icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final bool first;
  final bool last;

  const _TimelineRow({
    required this.icon,
    required this.title,
    this.subtitle,
    this.onTap,
    this.first = false,
    this.last = false,
  });

  const _TimelineRow.duty({required String name})
    : this(icon: null, title: name);

  _TimelineRow copyWith({required bool first, required bool last}) =>
      _TimelineRow(
        icon: icon,
        title: title,
        subtitle: subtitle,
        onTap: onTap,
        first: first,
        last: last,
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final subtitle = this.subtitle;
    final icon = this.icon;
    // 丸の中心を、1行目の文字の中心にそろえる
    const center = 8.0 + 12.0;

    final rail = SizedBox(
      width: _railWidth,
      child: Stack(
        children: [
          if (!first)
            Positioned(
              left: _railWidth / 2 - 0.5,
              width: 1,
              top: 0,
              height: center,
              child: ColoredBox(color: colors.outlineVariant),
            ),
          if (!last)
            Positioned(
              left: _railWidth / 2 - 0.5,
              width: 1,
              top: center,
              bottom: 0,
              child: ColoredBox(color: colors.outlineVariant),
            ),
          Positioned(
            top: center - _circle / 2,
            left: (_railWidth - _circle) / 2,
            width: _circle,
            height: _circle,
            child: Center(
              child: icon == null
                  ? Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        color: colors.primary,
                        shape: BoxShape.circle,
                      ),
                    )
                  : Container(
                      width: _circle,
                      height: _circle,
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerLow,
                        shape: BoxShape.circle,
                        border: Border.all(color: colors.outlineVariant),
                      ),
                      child: Icon(
                        icon,
                        size: 18,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );

    return InkWell(
      onTap: onTap,
      child: IntrinsicHeight(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              rail,
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: theme.textTheme.bodyLarge),
                      if (subtitle != null)
                        Text(
                          subtitle,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
