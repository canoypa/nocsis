import 'package:material_ui/material_ui.dart';
import 'package:nocsis/features/console/dayduty/day_events.dart';
import 'package:nocsis/features/console/dayduty/schedule_provider.dart';

/// 折り畳んだ日直のない日の、期間と理由。「12/24 (木) – 1/7 (木)　冬休み」。収まらなければ理由を次の行に送る
class FoldedDaysText extends StatelessWidget {
  final ScheduleRow row;

  const FoldedDaysText(this.row, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final first = shortMonthDayWeekday(row.days.first.date);
    final last = shortMonthDayWeekday(row.days.last.date);

    return Wrap(
      spacing: 16,
      children: [
        Text(row.openEnded ? '$first から' : '$first – $last', style: style),
        Text(noDutyReason(row.days.first.events) ?? '日直なし', style: style),
      ],
    );
  }
}
