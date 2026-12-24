import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/core/dialog.dart';
import 'package:nocsis/features/console/dayduty/rules/field_error.dart';
import 'package:nocsis/features/console/dayduty/rules/rule_repeat.dart';

String _format(DateTime date) =>
    '${date.year}年${date.month}月${date.day}日'
    '（${weekdayNames[date.weekday - 1]}）';

/// 押すと日付を選ぶダイアログを開く欄。[onCleared] があれば、選んだ日を消せる
class DateField extends StatefulWidget {
  final String label;
  final DateTime? value;
  final DateTime? firstDate;

  /// 日本の今日。何も選んでいなければ、この日の月を開く
  final DateTime today;
  final String? errorText;

  /// エラーを出したときに下が動かないよう、エラーの行をいつも空けておく
  final bool reservesError;
  final bool enabled;
  final FocusNode? focusNode;
  final ValueChanged<DateTime> onChanged;
  final VoidCallback? onCleared;

  const DateField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    required this.today,
    this.onCleared,
    this.firstDate,
    this.errorText,
    this.reservesError = false,
    this.focusNode,
    this.enabled = true,
  });

  @override
  State<DateField> createState() => _DateFieldState();
}

class _DateFieldState extends State<DateField> {
  late final _text = TextEditingController(text: _textOf(widget.value));

  static String _textOf(DateTime? value) => value == null ? '' : _format(value);

  @override
  void didUpdateWidget(DateField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != oldWidget.value) _text.text = _textOf(widget.value);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final first = widget.firstDate ?? DateTime(2000);
    final initial = widget.value ?? widget.today;
    final picked = await showHistoryDialog<DateTime>(
      context,
      builder: (context) => DatePickerDialog(
        initialDate: initial.isBefore(first) ? first : initial,
        firstDate: first,
        lastDate: DateTime(2100),
        currentDate: widget.today,
      ),
    );
    if (picked != null) widget.onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    final DateField(:label, :enabled, :value, :errorText, :onCleared) = widget;
    return TextField(
      controller: _text,
      focusNode: widget.focusNode,
      readOnly: true,
      enabled: enabled,
      onTap: _pick,
      decoration: InputDecoration(
        labelText: label,
        helperText: widget.reservesError ? ' ' : null,
        error: errorText == null ? null : FieldError(errorText),
        prefixIcon: const Icon(Symbols.calendar_today),
        suffixIcon: onCleared != null && value != null
            ? IconButton(
                icon: const Icon(Symbols.close),
                tooltip: '$labelを消す',
                onPressed: enabled ? onCleared : null,
              )
            : null,
      ),
    );
  }
}
