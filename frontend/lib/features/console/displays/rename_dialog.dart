import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/basic_dialog.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/features/console/displays/display_name.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/displays.dart';
import 'package:nocsis/routes/dialog_page.dart';

class RenameDisplayDialog extends ConsumerStatefulWidget {
  final String groupId;
  final Display display;

  const RenameDisplayDialog({
    super.key,
    required this.groupId,
    required this.display,
  });

  @override
  ConsumerState<RenameDisplayDialog> createState() =>
      _RenameDisplayDialogState();
}

class _RenameDisplayDialogState extends ConsumerState<RenameDisplayDialog> {
  late final _name = TextEditingController(text: widget.display.name);
  bool _submitting = false;
  ModalRoute<void>? _route;

  // 閉じ始めたダイアログもしばらく mounted のままなので、mounted では見分けない
  bool get _isOpen => _route?.isCurrent ?? false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  String? _error;

  bool get _canSubmit => !_submitting && isValidDisplayName(_name.text);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _submitting = true;
      _error = null;
    });

    // 返事を待つ間に閉じられても、一覧は読み直し、失敗は SnackBar で知らせる
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    bool succeeded;
    try {
      final client = await container.read(apiClientProvider.future);
      final response = await client.apiV1GroupsGroupIdDisplaysDisplayIdPatch(
        groupId: widget.groupId,
        displayId: widget.display.id,
        body: DisplayPatchJson(name: _name.text.trim()),
      );
      succeeded = response.isSuccessful;
    } catch (_) {
      succeeded = false;
    }

    if (succeeded) {
      container.invalidate(displaysProvider(widget.groupId));
      if (mounted && _isOpen) closeDialog(context);
      return;
    }

    const message = '名前を変更できませんでした。';
    if (!_isOpen) {
      messenger.showSnackBar(const SnackBar(content: Text(message)));
      return;
    }
    setState(() {
      _submitting = false;
      _error = message;
    });
  }

  @override
  Widget build(BuildContext context) {
    return BasicDialog(
      title: '名前を変更',
      content: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          TextField(
            controller: _name,
            autofocus: true,
            maxLength: 50,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _canSubmit ? _submit() : null,
            decoration: const InputDecoration(labelText: '名前'),
          ),
          if (_error case final error?) BasicDialogError(error),
        ],
      ),
      actions: [
        const BasicDialogCancelButton(),
        TextButton(
          onPressed: _canSubmit ? _submit : null,
          child: const Text('保存'),
        ),
      ],
    );
  }
}
