import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/basic_dialog.dart';
import 'package:nocsis/core/dialog.dart';
import 'package:nocsis/features/console/dayduty/schedule_provider.dart';
import 'package:nocsis/generated/api_client/api.swagger.dart';
import 'package:nocsis/providers/api_client.dart';

/// 日直を変える確認のダイアログ。確定すると [change] を送り、予定を読み直してから閉じる。
/// 開いているシートは、閉じたときには新しい日直になっている
class DaydutyChangeDialog extends StatefulWidget {
  final String groupId;
  final String title;
  final String description;
  final String confirmLabel;

  /// 変更を送る。送れたかを返す
  final Future<bool> Function(Api client) change;

  const DaydutyChangeDialog({
    super.key,
    required this.groupId,
    required this.title,
    required this.description,
    required this.confirmLabel,
    required this.change,
  });

  @override
  State<DaydutyChangeDialog> createState() => _DaydutyChangeDialogState();
}

class _DaydutyChangeDialogState extends State<DaydutyChangeDialog> {
  bool _submitting = false;
  bool _failed = false;

  Future<void> _submit() async {
    setState(() {
      _submitting = true;
      _failed = false;
    });
    final container = ProviderScope.containerOf(context, listen: false);
    final schedule = scheduleProvider(widget.groupId);
    final succeeded = await runDialogOperation(context, () async {
      try {
        final client = await container.read(apiClientProvider.future);
        if (!await widget.change(client)) return false;
      } catch (_) {
        return false;
      }
      container.invalidate(schedule);
      // 読み直せなくても変更は済んでいる。予定の場所が読めなかったことを出す
      await container.read(schedule.future).then((_) {}, onError: (_) {});
      return true;
    });
    if (!mounted) return;
    if (succeeded) {
      closeDialog(context);
      return;
    }
    // 断られたときは、ほかの人が先に変えたかもしれない。読み直して今の日直を出す
    container.invalidate(schedule);
    setState(() {
      _submitting = false;
      _failed = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    return BasicDialog(
      title: widget.title,
      content: Text(widget.description),
      problem: _failed,
      actions: [
        const BasicDialogCancelButton(),
        TextButton(
          onPressed: _submitting ? null : _submit,
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}
