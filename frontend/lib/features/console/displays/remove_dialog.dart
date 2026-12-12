import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/basic_dialog.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/displays.dart';
import 'package:nocsis/core/dialog.dart';
import 'package:nocsis/core/page_operation.dart';

class RemoveDisplayDialog extends StatefulWidget {
  final String groupId;
  final Display display;

  const RemoveDisplayDialog({
    super.key,
    required this.groupId,
    required this.display,
  });

  @override
  State<RemoveDisplayDialog> createState() => _RemoveDisplayDialogState();
}

class _RemoveDisplayDialogState extends State<RemoveDisplayDialog> {
  bool _submitting = false;
  bool _failed = false;

  Future<void> _submit() async {
    setState(() {
      _submitting = true;
      _failed = false;
    });
    final container = ProviderScope.containerOf(context, listen: false);
    final succeeded = await runDialogOperation(
      context,
      () => deleteDisplay(container, widget.groupId, widget.display.id),
    );
    container.invalidate(displaysProvider(widget.groupId));
    if (!mounted) return;
    if (succeeded) {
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
    return BasicDialog(
      title: '「${widget.display.name}」の登録を解除しますか？',
      content: const Text('この端末には予定や天気が表示されなくなります。また使うときは登録し直してください。'),
      problem: _failed,
      actions: [
        const BasicDialogCancelButton(),
        TextButton(
          onPressed: _submitting ? null : _submit,
          child: const Text('登録を解除'),
        ),
      ],
    );
  }
}

/// 端末の登録を解除する。解除できたかを返す。もう無い端末は解除できたとする
Future<bool> deleteDisplay(
  ProviderContainer container,
  String groupId,
  String displayId,
) async {
  bool succeeded;
  try {
    final client = await container.read(apiClientProvider.future);
    final response = await client.apiV1GroupsGroupIdDisplaysDisplayIdDelete(
      groupId: groupId,
      displayId: displayId,
    );
    succeeded = response.isSuccessful || response.statusCode == 404;
  } catch (_) {
    succeeded = false;
  }
  return succeeded;
}

class ActiveDisplayBuilder extends ConsumerWidget {
  final String groupId;
  final String displayId;
  final Widget Function(Display display) builder;

  const ActiveDisplayBuilder({
    super.key,
    required this.groupId,
    required this.displayId,
    required this.builder,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final display = ref
        .watch(displaysProvider(groupId))
        .value
        ?.where((d) => d.id == displayId && d.removedAt == null)
        .firstOrNull;
    return display == null ? const SizedBox.shrink() : builder(display);
  }
}
