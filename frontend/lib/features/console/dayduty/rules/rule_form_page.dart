import 'package:chopper/chopper.dart' as chopper;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/notice_text.dart';
import 'package:nocsis/components/page_body.dart';
import 'package:nocsis/components/problem_notice.dart';
import 'package:nocsis/components/subpage_scaffold.dart';
import 'package:nocsis/core/dialog.dart';
import 'package:nocsis/core/in_app_navigation.dart';
import 'package:nocsis/core/page_operation.dart';
import 'package:nocsis/features/console/dayduty/rules/field_error.dart';
import 'package:nocsis/features/console/dayduty/rules/rule_delete_dialog.dart';
import 'package:nocsis/features/console/dayduty/rules/rule_kind.dart';
import 'package:nocsis/features/console/dayduty/rules/rules_page.dart';
import 'package:nocsis/features/console/dayduty/rules/rule_schedule.dart';
import 'package:nocsis/features/console/dayduty/rules/rule_schedule_fields.dart';
import 'package:nocsis/features/console/dayduty/rules/rules_provider.dart';
import 'package:nocsis/features/console/dayduty/schedule_provider.dart';
import 'package:nocsis/features/console/members/members_provider.dart';
import 'package:nocsis/generated/api_client/api.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/current_group_id.dart';
import 'package:riverpod_annotation/experimental/scope.dart';

/// 日直の決まりを追加か変更する。[ruleId] があれば変更
@Dependencies([currentGroupId])
class DaydutyRuleFormPage extends ConsumerStatefulWidget {
  final RuleKind kind;
  final String? ruleId;

  const DaydutyRuleFormPage({super.key, required this.kind, this.ruleId});

  @override
  ConsumerState<DaydutyRuleFormPage> createState() =>
      _DaydutyRuleFormPageState();
}

class _DaydutyRuleFormPageState extends ConsumerState<DaydutyRuleFormPage> {
  final _student = TextEditingController();
  final _studentFocus = FocusNode();
  final _fields = GlobalKey<RuleScheduleFieldsState>();

  /// 名前。欄のない種類でも、置き換えで消さないよう持ち回る
  final _name = TextEditingController();
  String? _member;

  /// 変更する決まりを読めるまでは null
  RuleSchedule? _schedule;

  /// 生徒を選ばずに保存を押した。選ぶまでエラーを出す
  bool _studentMissing = false;
  bool _submitting = false;

  /// 削除した。読み直した一覧には無いが、離れるまでは消す前の中身を出しておく
  DaydutyRule? _deleted;

  @override
  void initState() {
    super.initState();
    if (widget.ruleId == null) {
      _schedule = RuleSchedule.oneDay(ref.read(scheduleStartProvider));
    }
    _student.addListener(_forgetUnmatchedStudent);
  }

  /// 選んだ後に欄の名前を打ち換えたら、選んだ生徒を外す。欄と送る生徒を食い違わせない
  void _forgetUnmatchedStudent() {
    final member = _member;
    if (member == null) return;
    final students = ref.read(
      membersProvider(ref.read(currentGroupIdProvider)),
    );
    final list = students.value;
    if (list == null) return;
    final name = list.where((s) => s.id == member).firstOrNull?.name;
    if (name != _student.text) setState(() => _member = null);
  }

  @override
  void dispose() {
    _student.dispose();
    _studentFocus.dispose();
    _name.dispose();
    super.dispose();
  }

  void _back(String groupId) => leaveToParent(
    context,
    goParent: () => context.go(widget.kind.listLocation(groupId)),
  );

  void _update(RuleSchedule schedule) => setState(() => _schedule = schedule);

  /// 誤りのある欄にエラーを出し、上から最初の欄へフォーカスを移す
  bool _validate() {
    final studentMissing = widget.kind == RuleKind.exclusion && _member == null;
    setState(() => _studentMissing = studentMissing);
    if (studentMissing) _studentFocus.requestFocus();
    final valid = _fields.currentState!.validate(focus: !studentMissing);
    return !studentMissing && valid;
  }

  Future<void> _save(String groupId) async {
    if (_submitting || !_validate()) return;
    setState(() => _submitting = true);
    final container = ProviderScope.containerOf(context, listen: false);
    final summary = _name.text.trim();
    final body = _schedule!.toApi(
      member: _member,
      summary: summary.isEmpty ? null : summary,
    );
    final ruleId = widget.ruleId;

    final succeeded = await runPageOperation(context, () async {
      try {
        final client = await container.read(apiClientProvider.future);
        final chopper.Response<DaydutyRule> response = ruleId == null
            ? await client.apiV1GroupsGroupIdDaydutyRulesPost(
                groupId: groupId,
                body: body,
              )
            : await client.apiV1GroupsGroupIdDaydutyRulesRuleIdPut(
                groupId: groupId,
                ruleId: ruleId,
                body: body,
              );
        return response.isSuccessful;
      } catch (_) {
        return false;
      }
    });
    if (succeeded) await _refresh(container, groupId);
    if (!mounted) return;
    if (succeeded) {
      if (!isLeavingPage(context)) _back(groupId);
      return;
    }
    setState(() => _submitting = false);
  }

  /// 一覧と予定を読み直す。戻った一覧に古い中身を出さない
  Future<void> _refresh(ProviderContainer container, String groupId) async {
    container.invalidate(scheduleProvider(groupId));
    container.invalidate(daydutyRulesProvider(groupId));
    try {
      await container.read(daydutyRulesProvider(groupId).future);
    } catch (_) {
      // 読めなければ一覧が知らせる
    }
  }

  Future<void> _delete(String groupId, DaydutyRule rule) async {
    var deleted = false;
    await showHistoryDialog<void>(
      context,
      builder: (_) => RuleDeleteDialog(
        groupId: groupId,
        rule: rule,
        onDeleted: () => deleted = true,
      ),
    );
    if (!deleted || !mounted) return;
    setState(() => _deleted = rule);
    final container = ProviderScope.containerOf(context, listen: false);
    await _refresh(container, groupId);
    if (mounted) _back(groupId);
  }

  @override
  Widget build(BuildContext context) {
    final kind = widget.kind;
    final groupId = ref.watch(currentGroupIdProvider);
    // 日直のない日は生徒を選ばないので、生徒を読むのを待たない
    final students = kind == RuleKind.exclusion
        ? ref.watch(membersProvider(groupId))
        : const AsyncData(<Member>[]);
    final ruleId = widget.ruleId;
    final rules = ruleId == null
        ? null
        : ref.watch(daydutyRulesProvider(groupId));
    final rule =
        _deleted ??
        rules?.value
            ?.where((r) => r.id == ruleId && kind.matches(r))
            .firstOrNull;

    final today = ref.watch(scheduleStartProvider);
    if (_schedule == null && rule != null) {
      _member = rule.member?.id;
      _student.text = rule.member?.name ?? '';
      _name.text = rule.summary ?? '';
      _schedule = scheduleOf(rule, today: today);
    }

    final title = '${kind.noun}の${ruleId == null ? '追加' : '変更'}';
    final missing =
        (students.hasError && !students.hasValue) ||
        (rules != null &&
            ((rules.hasError && !rules.hasValue) ||
                (rules.hasValue && rule == null)));

    return SubpageScaffold(
      onBack: () => _back(groupId),
      child: PageBody(
        title: title,
        children: [
          if (missing)
            const NoticeText(unexpectedProblemMessage)
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: _form(groupId, students.value, rule, today),
            ),
        ],
      ),
    );
  }

  Widget _form(
    String groupId,
    List<Member>? students,
    DaydutyRule? rule,
    DateTime today,
  ) {
    final kind = widget.kind;
    // 読めなければ欄ごと消えるので、読めるまで入力させない
    final enabled = !_submitting && _schedule != null && students != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 24,
      children: [
        switch (kind) {
          RuleKind.exclusion => DropdownMenu<String>(
            controller: _student,
            focusNode: _studentFocus,
            expandedInsets: EdgeInsets.zero,
            trailingIcon: const Icon(Symbols.arrow_drop_down),
            selectedTrailingIcon: const Icon(Symbols.arrow_drop_up),
            decorationBuilder: (context, controller) => InputDecoration(
              labelText: '生徒',
              prefixIcon: const Icon(Symbols.person),
              // エラーを出したときに下の欄が動かないよう、行を先に空けておく
              helperText: ' ',
              error: _studentMissing ? const FieldError('生徒を選択してください。') : null,
            ),
            enabled: enabled,
            enableFilter: true,
            // 既定ではスマホで欄に入れず、打って絞り込めない
            requestFocusOnTap: true,
            initialSelection: _member,
            onSelected: (member) => setState(() {
              _member = member;
              _studentMissing = _studentMissing && member == null;
            }),
            dropdownMenuEntries: [
              for (final s in students ?? const <Member>[])
                DropdownMenuEntry(value: s.id, label: s.name),
            ],
          ),
          RuleKind.noDuty => TextField(
            controller: _name,
            enabled: enabled,
            maxLength: 50,
            decoration: const InputDecoration(
              labelText: '名前（任意）',
              prefixIcon: Icon(Symbols.edit),
            ),
          ),
        },
        RuleScheduleFields(
          key: _fields,
          schedule: _schedule,
          today: today,
          enabled: enabled,
          onChanged: _update,
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton(
              onPressed: enabled ? () => _save(groupId) : null,
              child: const Text('保存'),
            ),
            if (widget.ruleId != null)
              OutlinedButton(
                onPressed: enabled && rule != null
                    ? () => _delete(groupId, rule)
                    : null,
                child: const Text('削除'),
              ),
          ],
        ),
      ],
    );
  }
}
