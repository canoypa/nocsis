import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/core/dialog.dart';
import 'package:nocsis/features/console/dayduty/schedule_provider.dart';
import 'package:nocsis/features/console/dayduty/skip_dialog.dart';
import 'package:nocsis/features/console/dayduty/undo_dialog.dart';

/// 予定の1日を押して開くシート。その日の日直と、加えた変更と、日直を変える操作を出す。
/// 中身は予定から読むので、変えて予定を読み直すと、開いたまま新しい日直になる
class DaySheet extends ConsumerWidget {
  final String groupId;
  final DateTime date;

  const DaySheet({super.key, required this.groupId, required this.date});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final days = ref.watch(scheduleProvider(groupId)).value;
    final day = days == null ? null : dayOf(days, date);
    final members = day?.members ?? const [];
    final change = day?.change;

    return SafeArea(
      minimum: const EdgeInsets.only(bottom: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(monthDayWeekday(date), style: theme.textTheme.titleLarge),
                Text(
                  '日直 ${members.map((m) => m.name).join('、')}',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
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
    );
  }
}
