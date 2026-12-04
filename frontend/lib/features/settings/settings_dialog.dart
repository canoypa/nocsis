import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/routes/dialog_page.dart';
import 'package:nocsis/features/settings/dialog_form.dart';

/// 設定の変更のダイアログの枠。狭い幅では全画面にする
class SettingsDialog extends StatefulWidget {
  final Widget form;

  const SettingsDialog({super.key, required this.form});

  @override
  State<SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends State<SettingsDialog> {
  /// 画面を回して幅が変わっても、入力中のフォームを作り直さない
  final _contentKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final content = KeyedSubtree(key: _contentKey, child: widget.form);

    if (!isCompactDialog(context)) {
      return Dialog(backgroundColor: Colors.transparent, child: content);
    }
    return Dialog.fullscreen(
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: '閉じる',
            onPressed: () => closeDialog(context),
            icon: const Icon(Symbols.close),
          ),
        ),
        body: SafeArea(top: false, child: content),
      ),
    );
  }
}
