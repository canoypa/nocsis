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
import 'package:nocsis/core/page_operation.dart';
import 'package:nocsis/core/unexpected_failure.dart';
import 'package:nocsis/features/console/dayduty/rules/rule_kind.dart';
import 'package:nocsis/features/console/dayduty/rules/rule_schedule.dart';
import 'package:nocsis/features/console/dayduty/rules/rules_provider.dart';
import 'package:nocsis/features/console/dayduty/schedule_provider.dart';
import 'package:nocsis/generated/api_client/api.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/current_group_id.dart';
import 'package:nocsis/providers/pending_operations.dart';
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

/// 日直の決まりの一覧。行を押すと変更の画面を開き、スイッチで使うかどうかを切り替える
@Dependencies([currentGroupId])
class DaydutyRulesPage extends ConsumerStatefulWidget {
  final RuleKind kind;

  const DaydutyRulesPage({super.key, required this.kind});

  @override
  ConsumerState<DaydutyRulesPage> createState() => _DaydutyRulesPageState();
}

class _DaydutyRulesPageState extends ConsumerState<DaydutyRulesPage> {
  /// 保存が済むまで見せる、押した向き。決まりの ID ごと
  final _pending = <String, bool>{};

  /// 決まりの ID ごとの、最後に押した分の保存
  final _saving = <String, Future<bool>>{};

  Future<void> _change(String groupId, String ruleId, bool enabled) async {
    final container = ProviderScope.containerOf(context, listen: false);
    // 続けて押したときに、前の保存が後から届いて上書きしないよう、押した順に送る
    final saving = (_saving[ruleId] ?? Future.value(true)).then(
      (_) => _save(container, groupId, ruleId, enabled),
    );
    _saving[ruleId] = saving;
    setState(() => _pending[ruleId] = enabled);
    final succeeded = await runPageOperation(
      context,
      // 続けて押していれば、失敗したかは最後の保存で決まる
      () async => await saving || _saving[ruleId] != saving,
    );
    if (mounted && _saving[ruleId] == saving) {
      _saving.remove(ruleId);
      setState(() => _pending.remove(ruleId));
    }
    // ほかで変えられたか削除されたのかもしれないので、今の中身を見せる
    if (!succeeded) await refreshDaydutyRules(container, groupId);
  }

  Future<bool> _save(
    ProviderContainer container,
    String groupId,
    String ruleId,
    bool enabled,
  ) async {
    try {
      final client = await container.read(apiClientProvider.future);
      final response = await client.apiV1GroupsGroupIdDaydutyRulesRuleIdPatch(
        groupId: groupId,
        ruleId: ruleId,
        body: DaydutyRulePatchJson(enabled: enabled),
      );
      final saved = response.body;
      if (!succeededOrReport(response) || saved == null) return false;
      container.read(daydutyRuleListProvider(groupId).notifier).replace(saved);
      container.invalidate(scheduleProvider(groupId));
      return true;
    } catch (error, stack) {
      reportUnexpected(error, stack);
      return false;
    }
  }

  /// 下の画面を開く。スイッチの保存中は結果を待ち、失敗していれば、知らせが見えるよう一覧に留まる。
  /// ほかの移動がすでに待っているか、待つ間に戻ろうとしたら、開かない
  Future<void> _open(String location) async {
    final operations = ref.read(pendingOperationsProvider);
    if (operations.settling) return;
    final succeeded = operations.settle();
    final exitRequests = operations.exitRequests;
    if (!await succeeded || !mounted) return;
    if (operations.exitRequests != exitRequests) return;
    context.go(location, extra: openedInApp);
  }

  @override
  Widget build(BuildContext context) {
    final kind = widget.kind;
    final groupId = ref.watch(currentGroupIdProvider);
    final rules = ref
        .watch(daydutyRuleListProvider(groupId))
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
                onPressed: () => _open(kind.newLocation(groupId)),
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
                      _RuleTile(
                        rule: rule,
                        enabled: _pending[rule.id] ?? rule.enabled,
                        onChanged: (enabled) =>
                            _change(groupId, rule.id, enabled),
                        onOpen: () =>
                            _open(kind.editLocation(groupId, rule.id)),
                      ),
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

/// 除外日は生徒を見出しに、日直のない日は名前 (なければ繰り返しか期間) を見出しにし、残りを補足に出す。
class _RuleTile extends ConsumerWidget {
  final DaydutyRule rule;

  /// スイッチの向き
  final bool enabled;
  final ValueChanged<bool> onChanged;
  final VoidCallback onOpen;

  const _RuleTile({
    required this.rule,
    required this.enabled,
    required this.onChanged,
    required this.onOpen,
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
      titleAlignment: ListTileTitleAlignment.center,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 16,
        children: [
          // 行を押すと変更の画面が開き、スイッチだけが別に効くことを見分けられるようにする
          const SizedBox(height: 32, child: VerticalDivider(width: 1)),
          MergeSemantics(
            child: Semantics(
              label: [title, ...lines].join('、'),
              child: Switch(value: enabled, onChanged: onChanged),
            ),
          ),
        ],
      ),
      onTap: onOpen,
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
              // Switch は左右に 4dp の余白を持つ
              trailing: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 4),
                child: SkeletonBlock(width: 52, height: 32, radius: 16),
              ),
            ),
        ],
      ),
    );
  }
}
