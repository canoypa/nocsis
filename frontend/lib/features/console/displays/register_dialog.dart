import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/features/console/displays/code_field.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/features/console/displays/display_name.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/displays.dart';
import 'package:nocsis/routes/dialog_page.dart';

class RegisterDisplayDialog extends ConsumerStatefulWidget {
  final String groupId;

  const RegisterDisplayDialog({super.key, required this.groupId});

  @override
  ConsumerState<RegisterDisplayDialog> createState() =>
      _RegisterDisplayDialogState();
}

class _RegisterDisplayDialogState extends ConsumerState<RegisterDisplayDialog> {
  final _code = TextEditingController();
  final _name = TextEditingController();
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

  bool get _canSubmit =>
      !_submitting &&
      RegExp(r'^\d{6}$').hasMatch(_code.text) &&
      (_name.text.trim().isEmpty || isValidDisplayName(_name.text));

  @override
  void dispose() {
    _code.dispose();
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
    final int? status;
    try {
      final client = await container.read(apiClientProvider.future);
      final response = await client.apiV1GroupsGroupIdDisplaysPost(
        groupId: widget.groupId,
        body: DisplayCreateJson(code: _code.text, name: _name.text.trim()),
      );
      status = response.isSuccessful ? null : response.statusCode;
    } catch (_) {
      _fail('登録できませんでした。', messenger);
      return;
    }

    if (status == null) {
      container.invalidate(displaysProvider(widget.groupId));
      if (mounted && _isOpen) closeDialog(context);
      return;
    }

    _fail(switch (status) {
      404 => 'コードが違うか、期限が切れています。ディスプレイのコードを確かめてください。',
      429 => '間違いが続いたため、少し時間をおいてから入力してください。',
      _ => '登録できませんでした。',
    }, messenger);
  }

  void _fail(String message, ScaffoldMessengerState messenger) {
    if (!_isOpen) {
      messenger.showSnackBar(SnackBar(content: Text(message)));
      return;
    }
    setState(() {
      _submitting = false;
      _error = message;
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      icon: const Icon(Symbols.tv),
      title: const Text('コードで登録'),
      content: SizedBox(
        width: CodeField.width,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('ディスプレイに表示されているコードを入力してください。'),
            const SizedBox(height: 24),
            CodeField(
              controller: _code,
              errorText: _error,
              onChanged: (_) => setState(() {}),
              onSubmitted: () => _canSubmit ? _submit() : null,
            ),
            const SizedBox(height: 40),
            TextField(
              controller: _name,
              maxLength: 50,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _canSubmit ? _submit() : null,
              decoration: const InputDecoration(labelText: '名前（任意）'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => closeDialog(context),
          child: const Text('キャンセル'),
        ),
        TextButton(
          onPressed: _canSubmit ? _submit : null,
          child: const Text('登録'),
        ),
      ],
    );
  }
}
