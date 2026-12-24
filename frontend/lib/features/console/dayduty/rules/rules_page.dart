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
import 'package:nocsis/core/pending_operations_exit.dart';
import 'package:nocsis/core/unexpected_failure.dart';
import 'package:nocsis/features/console/dayduty/rules/rule_kind.dart';
import 'package:nocsis/features/console/dayduty/rules/rule_schedule.dart';
import 'package:nocsis/features/console/dayduty/rules/rules_provider.dart';
import 'package:nocsis/features/console/dayduty/schedule_provider.dart';
import 'package:nocsis/generated/api_client/api.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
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

/// 日直の決まりの一覧。行を押すと変更の画面を開き、スイッチで使うかどうかを切り替える
@Dependencies([currentGroupId])
class DaydutyRulesPage extends ConsumerStatefulWidget {
  final RuleKind kind;

  const DaydutyRulesPage({super.key, required this.kind});

  @override
  ConsumerState<DaydutyRulesPage> createState() => _DaydutyRulesPageState();
}

class _DaydutyRulesPageState extends ConsumerState<DaydutyRulesPage> {
  int _asked = 0;

  /// 下の画面を開く。スイッチの保存中は結果を待ち、失敗していれば、知らせが見えるよう一覧に留まる。
  /// 待つ間に続けて押されたら、最後のものだけを開く
  Future<void> _open(String location) async {
    final asked = ++_asked;
    if (!await settleBeforeExit(context)) return;
    if (!mounted || asked != _asked || isLeavingToParent(context)) return;
    context.go(location, extra: openedInApp);
  }

  @override
  Widget build(BuildContext context) {
    final kind = widget.kind;
    final groupId = ref.watch(currentGroupIdProvider);
    final rules = ref.watch(daydutyRulesProvider(groupId));
    // 読み直しに失敗しても、前に読めた一覧を出したままにする
    final shown = rules.value?.where(kind.matches).toList();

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
              switch (shown) {
                null when rules.hasError => const NoticeText(
                  unexpectedProblemMessage,
                ),
                null => const _Loading(),
                [] => const EmptyList('まだありません。'),
                _ => SegmentedList(
                  children: [
                    for (final rule in shown)
                      _RuleTile(
                        key: ValueKey(rule.id),
                        groupId: groupId,
                        rule: rule,
                        onOpen: () =>
                            _open(kind.editLocation(groupId, rule.id)),
                      ),
                  ],
                ),
              },
            ],
          ),
        ],
      ),
    );
  }
}

/// 除外日は生徒を見出しに、日直のない日は名前 (なければ繰り返しか期間) を見出しにし、残りを補足に出す。
/// スイッチは押したその場で効く
class _RuleTile extends ConsumerStatefulWidget {
  final String groupId;
  final DaydutyRule rule;
  final VoidCallback onOpen;

  const _RuleTile({
    super.key,
    required this.groupId,
    required this.rule,
    required this.onOpen,
  });

  @override
  ConsumerState<_RuleTile> createState() => _RuleTileState();
}

class _RuleTileState extends ConsumerState<_RuleTile> {
  /// 保存が済むまで見せる、押した向き
  bool? _pending;
  int _asked = 0;
  Future<bool> _saving = Future.value(true);

  Future<void> _change(bool enabled) async {
    final asked = ++_asked;
    setState(() => _pending = enabled);
    final container = ProviderScope.containerOf(context, listen: false);
    // 続けて押したときに、前の保存が後から届いて上書きしないよう、押した順に送る
    final saving = _saving.then((_) => _save(container, enabled));
    _saving = saving;
    final succeeded = await runPageOperation(context, () => saving);
    if (!succeeded) _settle(asked);
    // 読み直しは操作に含めない。含めると、読めない間は画面から離れられない
    final read = await refreshDaydutyRules(container, widget.groupId);
    // 読めなければ手元の一覧は保存の前のままなので、保存した向きを出しておく
    if (read) _settle(asked);
  }

  /// 続けて押していなければ、読んだ向きに戻す
  void _settle(int asked) {
    if (mounted && asked == _asked) setState(() => _pending = null);
  }

  Future<bool> _save(ProviderContainer container, bool enabled) async {
    try {
      final client = await container.read(apiClientProvider.future);
      final response = await client.apiV1GroupsGroupIdDaydutyRulesRuleIdPatch(
        groupId: widget.groupId,
        ruleId: widget.rule.id,
        body: DaydutyRulePatchJson(enabled: enabled),
      );
      return succeededOrReport(response);
    } catch (error, stack) {
      reportUnexpected(error, stack);
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final rule = widget.rule;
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
              child: Switch(
                value: _pending ?? rule.enabled,
                onChanged: _change,
              ),
            ),
          ),
        ],
      ),
      onTap: widget.onOpen,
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
