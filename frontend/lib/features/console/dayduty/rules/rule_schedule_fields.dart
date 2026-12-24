import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/core/window_size_class.dart';
import 'package:nocsis/features/console/dayduty/rules/date_field.dart';
import 'package:nocsis/features/console/dayduty/rules/field_error.dart';
import 'package:nocsis/features/console/dayduty/rules/rule_repeat.dart';
import 'package:nocsis/features/console/dayduty/rules/rule_schedule.dart';

/// 繰り返しの選択肢。`custom` なら、間隔や曜日を下の欄で決める
typedef _RepeatChoice = ({bool custom, RuleRepeat? repeat});

/// 日付と繰り返しの入力欄
class RuleScheduleFields extends StatefulWidget {
  /// まだ読めていなければ null。欄だけ出して、値の所を空けておく
  final RuleSchedule? schedule;

  /// 日本の今日
  final DateTime today;
  final bool enabled;
  final ValueChanged<RuleSchedule> onChanged;

  const RuleScheduleFields({
    super.key,
    required this.schedule,
    required this.today,
    required this.enabled,
    required this.onChanged,
  });

  @override
  State<RuleScheduleFields> createState() => RuleScheduleFieldsState();
}

class RuleScheduleFieldsState extends State<RuleScheduleFields> {
  final _interval = TextEditingController();
  final _intervalFocus = FocusNode();
  final _untilFocus = FocusNode();
  late bool _custom;
  bool _showErrors = false;

  @override
  void initState() {
    super.initState();
    _adopt();
  }

  @override
  void didUpdateWidget(RuleScheduleFields oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.schedule == null && widget.schedule != null) _adopt();
  }

  /// 渡された日付と繰り返しに、欄の形を合わせる
  void _adopt() {
    final schedule = widget.schedule;
    final repeat = schedule?.repeat;
    _custom =
        schedule != null &&
        repeat != null &&
        !RuleRepeat.commonOf(schedule.start).contains(repeat);
    _interval.text = '${repeat?.interval ?? 1}';
  }

  @override
  void dispose() {
    _interval.dispose();
    _intervalFocus.dispose();
    _untilFocus.dispose();
    super.dispose();
  }

  String? get _intervalError =>
      _custom && _interval.text.isEmpty ? '数字を入力してください。' : null;

  String? get _untilError {
    final schedule = widget.schedule;
    if (schedule == null || !schedule.endsBeforeFirst) return null;
    final first = schedule.firstOccurrence;
    return '${first.year}年${first.month}月${first.day}日以降の日を選択してください。';
  }

  /// 入力に誤りがなければ true。あれば欄に出し、[focus] ならその欄へフォーカスを移す
  bool validate({required bool focus}) {
    final invalid = _intervalError != null
        ? _intervalFocus
        : _untilError != null
        ? _untilFocus
        : null;
    setState(() => _showErrors = invalid != null);
    if (focus) invalid?.requestFocus();
    return invalid == null;
  }

  void _changeRepeat(RuleRepeat? repeat) =>
      widget.onChanged(widget.schedule!.withRepeat(repeat));

  void _choose(_RepeatChoice? choice) {
    if (choice == null || (choice.custom && _custom)) return;
    setState(() => _custom = choice.custom);
    _interval.text = '1';
    _changeRepeat(
      choice.custom
          ? RuleRepeat.every(RepeatUnit.week, widget.schedule!.start)
          : choice.repeat,
    );
  }

  void _changeInterval(String text) {
    // 空のときの誤りを出し入れする
    setState(() {});
    if (int.tryParse(text) case final interval?) {
      _changeRepeat(widget.schedule!.repeat!.withInterval(interval));
    }
  }

  @override
  Widget build(BuildContext context) {
    final RuleScheduleFields(:schedule, :today, :enabled) = widget;
    final repeat = schedule?.repeat;

    final start = DateField(
      label: '開始日',
      today: today,
      value: schedule?.start,
      enabled: enabled,
      onChanged: (date) => widget.onChanged(schedule!.withStart(date)),
    );
    final end = DateField(
      label: '終了日',
      today: today,
      value: schedule?.end,
      firstDate: schedule?.start,
      enabled: enabled,
      onChanged: (date) => widget.onChanged(schedule!.withEnd(date)),
    );
    final repeatMenu = DropdownMenu<_RepeatChoice>(
      expandedInsets: EdgeInsets.zero,
      selectOnly: true,
      label: const Text('繰り返し'),
      leadingIcon: const Icon(Symbols.repeat),
      trailingIcon: const Icon(Symbols.arrow_drop_down),
      selectedTrailingIcon: const Icon(Symbols.arrow_drop_up),
      enabled: enabled,
      initialSelection: schedule == null
          ? null
          : (custom: _custom, repeat: _custom ? null : repeat),
      onSelected: _choose,
      dropdownMenuEntries: [
        if (schedule != null) ...[
          const DropdownMenuEntry(
            value: (custom: false, repeat: null),
            label: '繰り返さない',
          ),
          for (final common in RuleRepeat.commonOf(schedule.start))
            DropdownMenuEntry(
              value: (custom: false, repeat: common),
              label: common.labelOf(schedule.start),
            ),
          const DropdownMenuEntry(
            value: (custom: true, repeat: null),
            label: 'カスタム',
          ),
        ],
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 24,
      children: [
        _Pair(start, end),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 16,
          children: [
            _Pair(
              repeatMenu,
              _custom && repeat != null ? _every(schedule!, repeat) : null,
            ),
            if (_custom && repeat?.unit == RepeatUnit.week)
              _weekdays(repeat!)
            else if (_custom && repeat?.unit == RepeatUnit.month)
              _Pair(_monthlyOn(schedule!, repeat!), null),
            if (repeat != null)
              _Pair(
                DateField(
                  label: '繰り返しの終了日（任意）',
                  today: today,
                  value: schedule!.until,
                  firstDate: schedule.firstOccurrence,
                  enabled: enabled,
                  focusNode: _untilFocus,
                  errorText: _showErrors ? _untilError : null,
                  onChanged: (date) =>
                      widget.onChanged(schedule.withUntil(date)),
                  onCleared: () => widget.onChanged(schedule.withUntil(null)),
                ),
                null,
              ),
          ],
        ),
      ],
    );
  }

  Widget _every(RuleSchedule schedule, RuleRepeat repeat) {
    final error = _showErrors ? _intervalError : null;
    final fields = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        SizedBox(
          width: 112,
          child: TextField(
            controller: _interval,
            focusNode: _intervalFocus,
            enabled: widget.enabled,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp('^[1-9][0-9]?')),
            ],
            onChanged: _changeInterval,
            decoration: InputDecoration(
              labelText: '繰り返す間隔',
              // 文は欄の幅に収まらないので、欄は色だけ変えて、文は単位の欄の下まで使う
              error: error == null ? null : const SizedBox.shrink(),
            ),
          ),
        ),
        Expanded(
          child: Semantics(
            label: '単位',
            child: DropdownMenu<RepeatUnit>(
              expandedInsets: EdgeInsets.zero,
              selectOnly: true,
              trailingIcon: const Icon(Symbols.arrow_drop_down),
              selectedTrailingIcon: const Icon(Symbols.arrow_drop_up),
              enabled: widget.enabled,
              initialSelection: repeat.unit,
              onSelected: (unit) {
                if (unit == null || unit == repeat.unit) return;
                _changeRepeat(
                  RuleRepeat.every(
                    unit,
                    schedule.start,
                    interval: repeat.interval,
                  ),
                );
              },
              dropdownMenuEntries: [
                for (final unit in RepeatUnit.values)
                  DropdownMenuEntry(value: unit, label: unit.label),
              ],
            ),
          ),
        ),
      ],
    );
    if (error == null) return fields;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        fields,
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: FieldError(error),
        ),
      ],
    );
  }

  Widget _weekdays(RuleRepeat repeat) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (var day = 1; day <= 7; day++)
        FilterChip(
          label: Text(weekdayNames[day - 1]),
          tooltip: weekdayName(day),
          selected: repeat.weekdays.contains(day),
          onSelected: !widget.enabled
              ? null
              : (selected) {
                  final weekdays = selected
                      ? {...repeat.weekdays, day}
                      : repeat.weekdays.difference({day});
                  // 曜日が1つもない毎週は無いので、最後の1つは外さない
                  if (weekdays.isEmpty) return;
                  _changeRepeat(
                    RuleRepeat.weekly(weekdays, interval: repeat.interval),
                  );
                },
        ),
    ],
  );

  Widget _monthlyOn(RuleSchedule schedule, RuleRepeat repeat) =>
      DropdownMenu<MonthlyOn>(
        expandedInsets: EdgeInsets.zero,
        selectOnly: true,
        label: const Text('日'),
        trailingIcon: const Icon(Symbols.arrow_drop_down),
        selectedTrailingIcon: const Icon(Symbols.arrow_drop_up),
        enabled: widget.enabled,
        initialSelection: repeat.monthlyOn,
        onSelected: (on) {
          if (on == null) return;
          _changeRepeat(RuleRepeat.monthly(on, interval: repeat.interval));
        },
        dropdownMenuEntries: [
          for (final on in MonthlyOn.of(schedule.start))
            DropdownMenuEntry(value: on, label: on.labelOf(schedule.start)),
        ],
      );
}

/// 広い幅では左右に、狭い幅では上下に並べる。[second] がなくても、広い幅の左の列の幅は変えない
class _Pair extends StatelessWidget {
  final Widget first;
  final Widget? second;

  const _Pair(this.first, this.second);

  @override
  Widget build(BuildContext context) {
    if (context.windowSizeClass >= .medium) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 16,
        children: [
          Expanded(child: first),
          Expanded(child: second ?? const SizedBox.shrink()),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [first, ?second],
    );
  }
}
