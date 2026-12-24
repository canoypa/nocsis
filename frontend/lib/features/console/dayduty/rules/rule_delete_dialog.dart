import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/basic_dialog.dart';
import 'package:nocsis/core/dialog.dart';
import 'package:nocsis/features/console/dayduty/rules/rules_page.dart';
import 'package:nocsis/features/console/dayduty/schedule_provider.dart';
import 'package:nocsis/generated/api_client/api.swagger.dart';
import 'package:nocsis/providers/api_client.dart';

/// 決まりを削除するかを確かめる。削除できたら [onDeleted] を呼んで閉じる
class RuleDeleteDialog extends ConsumerStatefulWidget {
  final String groupId;
  final DaydutyRule rule;
  final VoidCallback onDeleted;

  const RuleDeleteDialog({
    super.key,
    required this.groupId,
    required this.rule,
    required this.onDeleted,
  });

  @override
  ConsumerState<RuleDeleteDialog> createState() => _RuleDeleteDialogState();
}

class _RuleDeleteDialogState extends ConsumerState<RuleDeleteDialog> {
  bool _submitting = false;
  bool _failed = false;

  Future<void> _submit() async {
    setState(() {
      _submitting = true;
      _failed = false;
    });
    final container = ProviderScope.containerOf(context, listen: false);
    final succeeded = await runDialogOperation(context, () async {
      try {
        final client = await container.read(apiClientProvider.future);
        final response = await client
            .apiV1GroupsGroupIdDaydutyRulesRuleIdDelete(
              groupId: widget.groupId,
              ruleId: widget.rule.id,
            );
        // ほかで先に削除されていても、望んだ状態になっている
        return response.isSuccessful || response.statusCode == 404;
      } catch (_) {
        return false;
      }
    });
    if (!mounted) return;
    if (succeeded) {
      widget.onDeleted();
      closeDialog(context);
      return;
    }
    setState(() {
      _submitting = false;
      _failed = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final rule = widget.rule;
    final member = rule.member;
    final label = ruleLabel(rule, today: ref.watch(scheduleStartProvider));
    return BasicDialog(
      title: member == null ? '日直のない日を削除' : '日直をしない日を削除',
      content: Text(
        member == null
            ? '「$label」を削除します。'
            : '${member.name}の日直をしない日「$label」を削除します。',
      ),
      problem: _failed,
      actions: [
        const BasicDialogCancelButton(),
        TextButton(
          onPressed: _submitting ? null : _submit,
          child: const Text('削除する'),
        ),
      ],
    );
  }
}
