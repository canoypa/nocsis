import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/basic_dialog.dart';
import 'package:nocsis/components/problem_notice.dart';
import 'package:nocsis/core/dialog.dart';
import 'package:nocsis/providers/pending_operations.dart';
import 'package:nocsis/core/window_size_class.dart';
import 'package:nocsis/features/console/dayduty/day_changes.dart';
import 'package:nocsis/features/console/dayduty/folded_days_text.dart';
import 'package:nocsis/features/console/dayduty/schedule_date.dart';
import 'package:nocsis/features/console/dayduty/schedule_provider.dart';
import 'package:nocsis/features/console/dayduty/schedule_skeleton.dart';
import 'package:nocsis/generated/api_client/api.swagger.dart';
import 'package:nocsis/providers/current_group_id.dart';
import 'package:riverpod_annotation/experimental/scope.dart';

const _title = '順番の入れ替え';

/// [date] の日直と順番を入れ替える人を、予定の日付と帯で選ぶ。
///
/// スマホは全画面ダイアログ (M3 の Full-screen dialog は compact だけ)、それより広い幅は基本のダイアログにする。
/// 全画面ダイアログの確定は押せなくせず ("Don't disable the confirmation button.")、選ばずに押したら選ぶ所のそばに
/// エラーを出す。基本のダイアログは、選ぶまで確定を押せなくする ("Disable confirming actions until a choice is made.")。
/// 閉じても失うのは選んだ1つだけなので、破棄の確認は出さない
@Dependencies([currentGroupId])
class DaydutySwapDialog extends ConsumerStatefulWidget {
  final DateTime date;

  const DaydutySwapDialog({super.key, required this.date});

  @override
  ConsumerState<DaydutySwapDialog> createState() => _DaydutySwapDialogState();
}

class _DaydutySwapDialogState extends ConsumerState<DaydutySwapDialog> {
  ScheduleDay? _selected;
  bool _submitting = false;
  bool _failed = false;

  /// 選ぶ所のそばに出す誤り
  String? _error;

  /// 誤りを出した回数。同じ誤りをもう一度出すときも、見える所まで動かす
  int _errorCount = 0;

  Future<void> _submit(
    DaydutySchedule$Rows$Item$Days$Item$Members$Item member,
  ) async {
    final selected = _selected;
    if (selected == null) {
      setState(() {
        _error = '入れ替える人を選択してください。';
        _errorCount++;
      });
      return;
    }
    final partner = selected.members.first;
    setState(() {
      _submitting = true;
      _failed = false;
      _error = null;
    });
    final groupId = ref.read(currentGroupIdProvider);
    // SnackBar の「取り消す」はダイアログを閉じた後に押す。ダイアログの ProviderScope は閉じると破棄されるので、
    // アプリの container を使う
    final container = ProviderScope.containerOf(
      Navigator.of(context, rootNavigator: true).context,
      listen: false,
    );
    final messenger = ScaffoldMessenger.of(context);
    final operations = container.read(pendingOperationsProvider);
    final exitRequests = operations.exitRequests;
    var blocked = false;
    DaydutyRecord? record;
    final succeeded = await operations.run(
      () => runDialogOperation(context, () async {
        final response = await sendDaydutyChange(
          container,
          groupId,
          (client) => client.apiV1GroupsGroupIdDaydutySwapsPost(
            groupId: groupId,
            body: DaydutySwapCreateJson(
              date: widget.date,
              member: member.id,
              partner: DaydutySwapCreateJson$Partner(
                date: selected.date,
                member: partner.id,
              ),
            ),
          ),
          expected: const {409, 422},
          onRejected: (status) => blocked = status == 422,
        );
        record = response?.body;
        return response != null;
      }),
    );
    if (!mounted) return;
    if (!succeeded) {
      setState(() {
        _submitting = false;
        _selected = null;
        // 日直をしない日に当たるのは選び直せば通るので選ぶ所に、ほかは見出しの直下に出す
        if (blocked) {
          _error = '入れ替えると、日直をしない日に当たる人がいます。ほかの人を選択してください。';
          _errorCount++;
        } else {
          _failed = true;
        }
      });
      return;
    }
    // 送っている間に閉じようとしていたら、結果を待っていたそちらが閉じる
    if (operations.exitRequests == exitRequests) closeDialog(context);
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
    final start = ref.watch(scheduleStartProvider);
    final schedule = ref.watch(scheduleProvider(groupId));
    final rows = schedule.value;
    final source = rows == null ? null : dayOf(rows, widget.date);
    final member = source?.members.firstOrNull;

    if (schedule.hasError && rows == null ||
        rows != null && (member == null || !source!.editable)) {
      return const BasicDialogNotice(
        title: _title,
        text: unexpectedProblemMessage,
      );
    }

    final description = member == null
        ? null
        : '${monthDayWeekday(widget.date)}の${member.name}と順番を入れ替える人を選択してください。';
    final list = rows == null
        ? const ScheduleSkeleton(rows: scheduleDays)
        : _Candidates(
            today: start,
            rows: rows,
            source: widget.date,
            sourceMemberId: member?.id,
            selected: _selected,
            onSelected: _submitting
                ? null
                : (day) => setState(() {
                    _selected = day;
                    _error = null;
                  }),
          );
    final error = _error;
    final errorText = error == null
        ? null
        : _FieldError(error, key: ValueKey(_errorCount));
    final submit = member == null || _submitting ? null : () => _submit(member);

    if (context.windowSizeClass < .medium) {
      final theme = Theme.of(context);
      return Dialog.fullscreen(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 64,
              child: Row(
                spacing: 4,
                children: [
                  const SizedBox(width: 4),
                  IconButton(
                    tooltip: '閉じる',
                    icon: const Icon(Symbols.close),
                    onPressed: () => closeDialog(context),
                  ),
                  Expanded(
                    child: Text(_title, style: theme.textTheme.titleLarge),
                  ),
                  // 全画面ダイアログの確定は押せなくしない。送っている間だけ止める
                  TextButton(
                    onPressed: _submitting ? null : submit,
                    child: const Text('入れ替える'),
                  ),
                  const SizedBox(width: 4),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 16,
                  children: [
                    if (_failed) const ProblemNotice(autofocus: true),
                    if (description != null)
                      Text(
                        description,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ?errorText,
                    list,
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    return BasicDialog(
      title: _title,
      supportingText: description,
      problem: _failed,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [?errorText, list],
      ),
      actions: [
        const BasicDialogCancelButton(),
        TextButton(
          onPressed: _selected == null ? null : submit,
          child: const Text('入れ替える'),
        ),
      ],
    );
  }
}

/// 選ぶ所のそばに出す誤り。入力欄のエラーと同じアイコンと色。候補を下まで送っていても見えるよう、出したら動かす
class _FieldError extends StatefulWidget {
  final String text;

  const _FieldError(this.text, {super.key});

  @override
  State<_FieldError> createState() => _FieldErrorState();
}

class _FieldErrorState extends State<_FieldError> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // 見えているときは動かさない
      Scrollable.ensureVisible(
        context,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.error;
    return Semantics(
      liveRegion: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Icon(Symbols.error, color: color, size: 20),
          Expanded(
            child: Text(
              widget.text,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: color),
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
  final String? sourceMemberId;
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
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return RadioGroup<DateTime>(
      groupValue: selected == null ? null : dateOnly(selected!.date),
      onChanged: (date) {
        final day = date == null ? null : dayOf(rows, date);
        if (day != null) onSelected?.call(day);
      },
      child: Column(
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
                  Expanded(
                    child: switch (row.days.single) {
                      final day when day.members.isNotEmpty => _Candidate(
                        date: row.firstDate,
                        name: day.members.map((m) => m.name).join('、'),
                        selected: selected?.date == day.date,
                        enabled:
                            row.firstDate != source &&
                            day.members.first.id != sourceMemberId &&
                            day.editable &&
                            onSelected != null,
                        colors: colors,
                        textStyle: theme.textTheme.bodyLarge,
                      ),
                      _ => const SizedBox(height: 48),
                    },
                  ),
                ],
              ),
        ],
      ),
    );
  }
}

class _Candidate extends StatelessWidget {
  final DateTime date;
  final String name;
  final bool selected;
  final bool enabled;
  final ColorScheme colors;
  final TextStyle? textStyle;

  const _Candidate({
    required this.date,
    required this.name,
    required this.selected,
    required this.enabled,
    required this.colors,
    required this.textStyle,
  });

  @override
  Widget build(BuildContext context) {
    // 選べない日は、無効の状態 (38%) にする
    return Opacity(
      opacity: enabled ? 1 : 0.38,
      child: Material(
        color: selected
            ? colors.secondaryContainer
            : colors.surfaceContainerHighest,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled
              ? () => RadioGroup.maybeOf<DateTime>(context)?.onChanged(date)
              : null,
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
            child: Row(
              children: [
                Expanded(child: Text(name, style: textStyle)),
                if (enabled) Radio<DateTime>(value: date),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
