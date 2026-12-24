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
  final _weekdayFocus = FocusNode();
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
    _weekdayFocus.dispose();
    _untilFocus.dispose();
    super.dispose();
  }

  String? get _intervalError =>
      _custom && _interval.text.isEmpty ? '数字を入力してください。' : null;

  String? get _weekdayError {
    final repeat = widget.schedule?.repeat;
    return repeat?.unit == RepeatUnit.week && repeat!.weekdays.isEmpty
        ? '曜日を選択してください。'
        : null;
  }

  String? get _untilError {
    final schedule = widget.schedule;
    if (schedule == null || !schedule.endsBeforeFirst) return null;
    final first = schedule.firstOccurrence;
    return '${first.year}年${first.month}月${first.day}日以降にしてください。';
  }

  /// 入力に誤りがなければ true。あれば欄に出し、[focus] ならその欄へフォーカスを移す
  bool validate({required bool focus}) {
    final invalid = _intervalError != null
        ? _intervalFocus
        : _weekdayError != null
        ? _weekdayFocus
        : _untilError != null
        ? _untilFocus
        : null;
    setState(() => _showErrors = invalid != null);
    if (focus) {
      invalid?.requestFocus();
      // 曜日のチップは、入力欄と違ってフォーカスを移しただけではスクロールされない
      if (invalid?.context case final context?) {
        Scrollable.ensureVisible(
          context,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
        );
      }
    }
    return invalid == null;
  }

  void _changeRepeat(RuleRepeat? repeat) =>
      widget.onChanged(widget.schedule!.withRepeat(repeat));

  void _choose(_RepeatChoice choice) {
    if (choice.custom && _custom) return;
    setState(() => _custom = choice.custom);
    _interval.text = '1';
    _changeRepeat(
      // 選んでいた繰り返しから細かく決められるよう、引き継ぐ
      choice.custom
          ? widget.schedule!.repeat ?? const RuleRepeat.weekly({})
          : choice.repeat,
    );
  }

  void _changeStart(DateTime date) {
    final schedule = widget.schedule!;
    final moved = schedule.withStart(date);
    // カスタムの曜日は自分で選んだものなので、開始日に合わせて変えない
    final keepsWeekdays = _custom && schedule.repeat?.unit == RepeatUnit.week;
    widget.onChanged(keepsWeekdays ? moved.withRepeat(schedule.repeat) : moved);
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
      onChanged: _changeStart,
    );
    final end = DateField(
      label: '終了日',
      today: today,
      value: schedule?.end,
      firstDate: schedule?.start,
      enabled: enabled,
      onChanged: (date) => widget.onChanged(schedule!.withEnd(date)),
    );
    final repeatMenu = _SelectField<_RepeatChoice>(
      label: '繰り返し',
      icon: Symbols.repeat,
      enabled: enabled,
      value: schedule == null
          ? null
          : (custom: _custom, repeat: _custom ? null : repeat),
      onSelected: _choose,
      options: {
        if (schedule != null) ...{
          (custom: false, repeat: null): '繰り返さない',
          for (final common in RuleRepeat.commonOf(schedule.start))
            (custom: false, repeat: common): common.labelOf(schedule.start),
          (custom: true, repeat: null): 'カスタム',
        },
      },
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
                  reservesError: true,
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
              helper: const SizedBox.shrink(),
              error: error == null ? null : const SizedBox.shrink(),
            ),
          ),
        ),
        Expanded(
          child: _SelectField<RepeatUnit>(
            label: '単位',
            showLabel: false,
            enabled: widget.enabled,
            value: repeat.unit,
            onSelected: (unit) {
              if (unit == repeat.unit) return;
              _changeRepeat(
                RuleRepeat.every(
                  unit,
                  schedule.start,
                  interval: repeat.interval,
                ),
              );
            },
            options: {for (final unit in RepeatUnit.values) unit: unit.label},
          ),
        ),
      ],
    );
    return _WithError(error: error, child: fields);
  }

  Widget _weekdays(RuleRepeat repeat) => _WithError(
    error: _showErrors ? _weekdayError : null,
    child: Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (var day = 1; day <= 7; day++)
          FilterChip(
            label: Text(weekdayNames[day - 1]),
            tooltip: weekdayName(day),
            focusNode: day == 1 ? _weekdayFocus : null,
            selected: repeat.weekdays.contains(day),
            onSelected: !widget.enabled
                ? null
                : (selected) => _changeRepeat(
                    RuleRepeat.weekly(
                      selected
                          ? {...repeat.weekdays, day}
                          : repeat.weekdays.difference({day}),
                      interval: repeat.interval,
                    ),
                  ),
          ),
      ],
    ),
  );

  Widget _monthlyOn(RuleSchedule schedule, RuleRepeat repeat) =>
      _SelectField<MonthlyOn>(
        label: '日',
        enabled: widget.enabled,
        value: repeat.monthlyOn,
        onSelected: (on) =>
            _changeRepeat(RuleRepeat.monthly(on, interval: repeat.interval)),
        options: {
          for (final on in MonthlyOn.of(schedule.start))
            on: on.labelOf(schedule.start),
        },
      );
}

/// 欄のまとまりの下に [error] を出す。出したときに下が動かないよう、行はいつも空けておく
class _WithError extends StatelessWidget {
  final String? error;
  final Widget child;

  const _WithError({required this.error, required this.child});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 4,
    children: [
      child,
      Visibility.maintain(
        visible: error != null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: FieldError(error ?? ''),
        ),
      ),
    ],
  );
}

/// 決まった選択肢から1つを選ぶ欄
class _SelectField<T> extends StatefulWidget {
  final String label;

  /// 項目名を見せるか。見せなくても、読み上げには使う
  final bool showLabel;
  final IconData? icon;
  final bool enabled;
  final T? value;

  /// 選べる値と、その文
  final Map<T, String> options;
  final ValueChanged<T> onSelected;

  const _SelectField({
    required this.label,
    this.showLabel = true,
    this.icon,
    required this.enabled,
    required this.value,
    required this.options,
    required this.onSelected,
  });

  @override
  State<_SelectField<T>> createState() => _SelectFieldState<T>();
}

class _SelectFieldState<T> extends State<_SelectField<T>> {
  late final _text = TextEditingController(text: _selected);

  String get _selected => widget.options[widget.value] ?? '';

  @override
  void didUpdateWidget(_SelectField<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    // DropdownMenu は、値が同じまま文だけ変わったときに、欄の文を変えない
    if (_text.text != _selected) _text.text = _selected;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final _SelectField(:label, :icon) = widget;
    // Web では selectOnly の DropdownMenu が、項目名も値も読み上げに出さない
    return MergeSemantics(
      child: Semantics(
        label: label,
        value: _selected,
        child: DropdownMenu<T>(
          controller: _text,
          expandedInsets: EdgeInsets.zero,
          selectOnly: true,
          label: widget.showLabel ? Text(label) : null,
          leadingIcon: icon == null ? null : Icon(icon),
          trailingIcon: const Icon(Symbols.arrow_drop_down),
          selectedTrailingIcon: const Icon(Symbols.arrow_drop_up),
          enabled: widget.enabled,
          initialSelection: widget.value,
          onSelected: (value) {
            if (value != null) widget.onSelected(value);
          },
          dropdownMenuEntries: [
            for (final MapEntry(key: value, value: text)
                in widget.options.entries)
              DropdownMenuEntry(value: value, label: text),
          ],
        ),
      ),
    );
  }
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
