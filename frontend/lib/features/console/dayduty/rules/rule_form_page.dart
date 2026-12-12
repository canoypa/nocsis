import 'package:chopper/chopper.dart' as chopper;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/notice_text.dart';
import 'package:nocsis/components/page_body.dart';
import 'package:nocsis/components/problem_notice.dart';
import 'package:nocsis/components/skeleton.dart';
import 'package:nocsis/components/subpage_scaffold.dart';
import 'package:nocsis/core/dialog.dart';
import 'package:nocsis/core/in_app_navigation.dart';
import 'package:nocsis/core/page_operation.dart';
import 'package:nocsis/features/console/dayduty/rules/date_field.dart';
import 'package:nocsis/features/console/dayduty/rules/rule_delete_dialog.dart';
import 'package:nocsis/features/console/dayduty/rules/rule_kind.dart';
import 'package:nocsis/features/console/dayduty/rules/rules_page.dart';
import 'package:nocsis/features/console/dayduty/rules/rule_schedule.dart';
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

  /// 日直のない日の名前
  final _name = TextEditingController();
  String? _member;
  RuleSchedule _schedule = const RuleSchedule();
  bool _filled = false;
  bool _submitting = false;

  /// 削除した。読み直した一覧には無いが、離れるまでは消す前の中身を出しておく
  DaydutyRule? _deleted;

  @override
  void initState() {
    super.initState();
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
    _name.dispose();
    super.dispose();
  }

  void _back(String groupId) => leaveToParent(
    context,
    goParent: () => context.go(widget.kind.listLocation(groupId)),
  );

  void _update(RuleSchedule schedule) => setState(() => _schedule = schedule);

  Future<void> _save(String groupId, String? member) async {
    if (_submitting) return;
    setState(() => _submitting = true);
    final container = ProviderScope.containerOf(context, listen: false);
    final schedule = widget.kind == RuleKind.noDuty
        ? _schedule.withSummary(_name.text)
        : _schedule;
    final body = schedule.toApi(member: member);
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

    if (!_filled && rule != null) {
      _filled = true;
      _member = rule.member?.id;
      _student.text = rule.member?.name ?? '';
      _name.text = rule.summary ?? '';
      _schedule = scheduleOf(rule);
    }

    final title = '${kind.noun}を${ruleId == null ? '追加' : '変更'}';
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
          switch (students.value) {
            _ when missing => const NoticeText(unexpectedProblemMessage),
            final list? when rules == null || rule != null => _Form(
              kind: kind,
              today: ref.watch(scheduleStartProvider),
              name: _name,
              students: list,
              student: _student,
              member: _member,
              schedule: _schedule,
              submitting: _submitting,
              onMemberChanged: (member) => setState(() => _member = member),
              onScheduleChanged: _update,
              onSave: (member) => _save(groupId, member),
              onDelete: rule == null ? null : () => _delete(groupId, rule),
            ),
            _ => const _Loading(),
          },
        ],
      ),
    );
  }
}

class _Form extends StatelessWidget {
  final RuleKind kind;
  final DateTime today;

  /// 日直のない日の名前
  final TextEditingController name;
  final List<Member> students;
  final TextEditingController student;
  final String? member;
  final RuleSchedule schedule;
  final bool submitting;
  final ValueChanged<String?> onMemberChanged;
  final ValueChanged<RuleSchedule> onScheduleChanged;
  final ValueChanged<String?> onSave;

  /// 変更のときだけ
  final VoidCallback? onDelete;

  const _Form({
    required this.kind,
    required this.today,
    required this.name,
    required this.students,
    required this.student,
    required this.member,
    required this.schedule,
    required this.submitting,
    required this.onMemberChanged,
    required this.onScheduleChanged,
    required this.onSave,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final member = this.member;
    final repeats = schedule.repeat != RuleRepeat.none;
    final canSave =
        !submitting &&
        (kind == RuleKind.noDuty || member != null) &&
        schedule.isComplete &&
        !schedule.hasNoOccurrence;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 24,
      children: [
        if (kind == RuleKind.exclusion)
          DropdownMenu<String>(
            controller: student,
            expandedInsets: EdgeInsets.zero,
            label: const Text('生徒'),
            trailingIcon: const Icon(Symbols.arrow_drop_down),
            selectedTrailingIcon: const Icon(Symbols.arrow_drop_up),
            enabled: !submitting,
            enableFilter: true,
            // 既定ではスマホで欄に入れず、打って絞り込めない
            requestFocusOnTap: true,
            initialSelection: member,
            onSelected: onMemberChanged,
            dropdownMenuEntries: [
              for (final s in students)
                DropdownMenuEntry(value: s.id, label: s.name),
            ],
          ),
        if (kind == RuleKind.noDuty)
          TextField(
            controller: name,
            enabled: !submitting,
            maxLength: 50,
            decoration: const InputDecoration(labelText: '名前 (任意)'),
          ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 16,
          children: [
            Expanded(
              child: DateField(
                label: '開始日',
                today: today,
                value: schedule.start,
                optional: repeats,
                enabled: !submitting,
                onChanged: (date) => onScheduleChanged(
                  schedule.copyWith(
                    start: () => date,
                    // 繰り返さないなら、1日だけのときに終了日を選ばずに済むよう、同じ日にそろえる
                    end:
                        !repeats &&
                            date != null &&
                            (schedule.end == null ||
                                schedule.end!.isBefore(date))
                        ? () => date
                        : null,
                  ),
                ),
              ),
            ),
            Expanded(
              child: DateField(
                label: '終了日',
                today: today,
                value: schedule.end,
                optional: repeats,
                firstDate: schedule.start,
                enabled: !submitting,
                errorText: schedule.hasNoOccurrence ? 'この期間に当たる日がありません。' : null,
                onChanged: (date) =>
                    onScheduleChanged(schedule.copyWith(end: () => date)),
              ),
            ),
          ],
        ),
        DropdownMenu<RuleRepeat>(
          expandedInsets: EdgeInsets.zero,
          label: const Text('繰り返し'),
          trailingIcon: const Icon(Symbols.arrow_drop_down),
          selectedTrailingIcon: const Icon(Symbols.arrow_drop_up),
          enabled: !submitting,
          initialSelection: schedule.repeat,
          onSelected: (repeat) {
            if (repeat == null) return;
            final RuleSchedule(:start, :end) = schedule;
            // 繰り返さないなら終了日は開始日より前にできないので、そろえる
            final clamp =
                repeat == RuleRepeat.none &&
                start != null &&
                (end == null || end.isBefore(start));
            onScheduleChanged(
              schedule.copyWith(
                repeat: repeat,
                end: clamp ? () => start : null,
              ),
            );
          },
          dropdownMenuEntries: [
            for (final repeat in RuleRepeat.values)
              DropdownMenuEntry(value: repeat, label: repeat.label),
          ],
        ),
        if (schedule.repeat == RuleRepeat.weekly)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var day = 1; day <= 7; day++)
                FilterChip(
                  label: Text(weekdayNames[day - 1]),
                  tooltip: '${weekdayNames[day - 1]}曜日',
                  selected: schedule.weekdays.contains(day),
                  onSelected: submitting
                      ? null
                      : (selected) => onScheduleChanged(
                          schedule.copyWith(
                            weekdays: selected
                                ? {...schedule.weekdays, day}
                                : schedule.weekdays.difference({day}),
                          ),
                        ),
                ),
            ],
          ),
        if (schedule.repeat == RuleRepeat.monthly)
          Row(
            spacing: 16,
            children: [
              Expanded(
                child: DropdownMenu<int>(
                  expandedInsets: EdgeInsets.zero,
                  label: const Text('週'),
                  enabled: !submitting,
                  initialSelection: schedule.ordinal,
                  onSelected: (ordinal) =>
                      onScheduleChanged(schedule.copyWith(ordinal: ordinal)),
                  dropdownMenuEntries: [
                    for (final ordinal in monthlyOrdinals)
                      DropdownMenuEntry(
                        value: ordinal,
                        label: ordinalLabel(ordinal),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: DropdownMenu<int>(
                  expandedInsets: EdgeInsets.zero,
                  label: const Text('曜日'),
                  enabled: !submitting,
                  initialSelection: schedule.weekday,
                  onSelected: (weekday) =>
                      onScheduleChanged(schedule.copyWith(weekday: weekday)),
                  dropdownMenuEntries: [
                    for (var day = 1; day <= 7; day++)
                      DropdownMenuEntry(
                        value: day,
                        label: '${weekdayNames[day - 1]}曜日',
                      ),
                  ],
                ),
              ),
            ],
          ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton(
              onPressed: canSave ? () => onSave(member) : null,
              child: const Text('保存'),
            ),
            if (onDelete case final onDelete?)
              OutlinedButton(
                onPressed: submitting ? null : onDelete,
                child: const Text('削除'),
              ),
          ],
        ),
      ],
    );
  }
}

/// 生徒と除外日を読むまで、欄の形だけ出す
class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 24,
      children: [
        Skeleton(child: SkeletonBlock(width: double.infinity, height: 56)),
        Skeleton(child: SkeletonBlock(width: double.infinity, height: 56)),
        Skeleton(child: SkeletonBlock(width: double.infinity, height: 56)),
        FilledButton(onPressed: null, child: Text('保存')),
      ],
    );
  }
}
