import 'package:nocsis/core/unexpected_failure.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/basic_dialog.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/displays.dart';
import 'package:nocsis/core/dialog.dart';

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
    succeeded = response.statusCode == 404 || succeededOrReport(response);
  } catch (error, stack) {
    reportUnexpected(error, stack);
    succeeded = false;
  }
  return succeeded;
}

/// 登録されている端末を開いている間だけ [builder] で描く。
/// ほかの端末などで解除されたら、中身の無いダイアログを残さないよう閉じる
class ActiveDisplayBuilder extends ConsumerStatefulWidget {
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
  ConsumerState<ActiveDisplayBuilder> createState() =>
      _ActiveDisplayBuilderState();
}

class _ActiveDisplayBuilderState extends ConsumerState<ActiveDisplayBuilder> {
  /// 閉じるのは1回だけ。closeDialog は履歴を戻すので、2回呼ぶと後ろの画面まで戻る
  var _closing = false;

  @override
  Widget build(BuildContext context) {
    final displays = ref.watch(displaysProvider(widget.groupId));
    final display = displays.value
        ?.where((d) => d.id == widget.displayId && d.removedAt == null)
        .firstOrNull;
    if (display != null) return widget.builder(display);
    if (!displays.isLoading && !_closing) {
      _closing = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) closeDialog(context);
      });
    }
    return const SizedBox.shrink();
  }
}
