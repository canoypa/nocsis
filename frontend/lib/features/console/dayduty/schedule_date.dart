import 'package:material_ui/material_ui.dart';

/// 日付と曜日。[untilText] を渡すと、曜日の代わりに出す。今日は塗る
class ScheduleDate extends StatelessWidget {
  static const _weekdays = ['月', '火', '水', '木', '金', '土', '日'];

  final DateTime date;
  final String? untilText;
  final bool isToday;

  const ScheduleDate({
    super.key,
    required this.date,
    required this.isToday,
    this.untilText,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final color = isToday ? colors.onPrimary : colors.onSurface;

    return Container(
      constraints: const BoxConstraints(minWidth: 48),
      // 左右は「〜12/31」が幅に収まり、隣の帯の左端がそろう分だけ空ける
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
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
            untilText ?? _weekdays[date.weekday - 1],
            style: theme.textTheme.labelSmall?.copyWith(
              color: isToday ? colors.onPrimary : colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
