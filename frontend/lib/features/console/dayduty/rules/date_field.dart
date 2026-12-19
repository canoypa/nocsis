import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/core/dialog.dart';

String _format(DateTime date) =>
    '${date.year}/${date.month.toString().padLeft(2, '0')}/'
    '${date.day.toString().padLeft(2, '0')}';

/// 押すと日付を選ぶダイアログを開く欄。[optional] なら、空のとき「なし」と出し、選んだ日を消せる
class DateField extends StatefulWidget {
  final String label;
  final DateTime? value;
  final bool optional;
  final DateTime? firstDate;

  /// 日本の今日。何も選んでいなければ、この日の月を開く
  final DateTime today;
  final String? errorText;
  final bool enabled;
  final ValueChanged<DateTime?> onChanged;

  const DateField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    required this.today,
    this.optional = false,
    this.firstDate,
    this.errorText,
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
    final initial = widget.value ?? widget.firstDate ?? widget.today;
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
    final DateField(:label, :optional, :enabled, :value) = widget;
    return TextField(
      controller: _text,
      readOnly: true,
      enabled: enabled,
      onTap: _pick,
      decoration: InputDecoration(
        labelText: label,
        hintText: optional ? 'なし' : null,
        floatingLabelBehavior: optional ? FloatingLabelBehavior.always : null,
        errorText: widget.errorText,
        suffixIcon: optional && value != null
            ? IconButton(
                icon: const Icon(Symbols.close),
                tooltip: '$labelを消す',
                onPressed: enabled ? () => widget.onChanged(null) : null,
              )
            : const Icon(Symbols.calendar_today),
      ),
    );
  }
}
