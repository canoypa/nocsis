import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/empty_list.dart';
import 'package:nocsis/components/notice_text.dart';
import 'package:nocsis/components/page_body.dart';
import 'package:nocsis/components/problem_notice.dart';
import 'package:nocsis/components/segmented_list.dart';
import 'package:nocsis/components/skeleton.dart';
import 'package:nocsis/components/subpage_scaffold.dart';
import 'package:nocsis/core/in_app_navigation.dart';
import 'package:nocsis/features/console/dayduty/rules/rule_kind.dart';
import 'package:nocsis/features/console/dayduty/rules/rule_schedule.dart';
import 'package:nocsis/features/console/dayduty/rules/rules_provider.dart';
import 'package:nocsis/features/console/dayduty/schedule_provider.dart';
import 'package:nocsis/generated/api_client/api.swagger.dart';
import 'package:nocsis/providers/current_group_id.dart';
import 'package:nocsis/routes/router.dart';
import 'package:riverpod_annotation/experimental/scope.dart';

/// 決まりの日付と繰り返しを、画面の形にする
RuleSchedule scheduleOf(DaydutyRule rule, {required DateTime today}) =>
    RuleSchedule.fromApi(
      start: rule.start?.date,
      end: rule.end?.date,
      recurrence: rule.recurrence,
      today: today,
    );

/// 決まりの名前。名前がなければ繰り返しか期間。確認の文などで決まりを指す
String ruleLabel(DaydutyRule rule, {required DateTime today}) =>
    rule.summary ?? scheduleOf(rule, today: today).label;

/// 日直の決まりの一覧。押すと変更の画面を開く
@Dependencies([currentGroupId])
class DaydutyRulesPage extends ConsumerWidget {
  final RuleKind kind;

  const DaydutyRulesPage({super.key, required this.kind});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groupId = ref.watch(currentGroupIdProvider);
    final rules = ref
        .watch(daydutyRulesProvider(groupId))
        .whenData((rules) => rules.where(kind.matches).toList());

    return SubpageScaffold(
      onBack: () => leaveToParent(
        context,
        goParent: () => ConsoleDayDutyPageRoute(groupId).go(context),
      ),
      child: PageBody(
        title: kind.title,
        description: kind.description,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 16,
            children: [
              FilledButton.tonalIcon(
                onPressed: () =>
                    context.go(kind.newLocation(groupId), extra: openedInApp),
                icon: const Icon(Symbols.add),
                label: const Text('追加'),
              ),
              switch (rules) {
                AsyncValue(hasError: true, hasValue: false) => const NoticeText(
                  unexpectedProblemMessage,
                ),
                AsyncValue(value: []) => const EmptyList('まだありません。'),
                AsyncValue(:final value?) => SegmentedList(
                  children: [
                    for (final rule in value)
                      _RuleTile(groupId: groupId, kind: kind, rule: rule),
                  ],
                ),
                _ => const _Loading(),
              },
            ],
          ),
        ],
      ),
    );
  }
}

/// 除外日は生徒を見出しに、日直のない日は名前 (なければ繰り返しか期間) を見出しにし、残りを補足に出す
class _RuleTile extends ConsumerWidget {
  final String groupId;
  final RuleKind kind;
  final DaydutyRule rule;

  const _RuleTile({
    required this.groupId,
    required this.kind,
    required this.rule,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(scheduleStartProvider);
    final schedule = scheduleOf(rule, today: today);
    final [title, ...lines] = [
      ?rule.member?.name ?? rule.summary,
      ?schedule.recurrenceLabel,
      ?schedule.periodLabel(today: today),
    ];

    return ListTile(
      title: Text(title),
      subtitle: lines.isEmpty ? null : Text(lines.join('\n')),
      isThreeLine: lines.length > 1,
      trailing: const Icon(Symbols.chevron_right),
      onTap: () =>
          context.go(kind.editLocation(groupId, rule.id), extra: openedInApp),
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) {
    return Skeleton(
      child: SegmentedList(
        children: [
          for (final (title, subtitle) in const [
            (96.0, 120.0),
            (120.0, 200.0),
            (96.0, 160.0),
          ])
            ListTile(
              title: Align(
                alignment: AlignmentDirectional.centerStart,
                child: SkeletonBlock(width: title),
              ),
              subtitle: Align(
                alignment: AlignmentDirectional.centerStart,
                child: SkeletonBlock(width: subtitle),
              ),
            ),
        ],
      ),
    );
  }
}
