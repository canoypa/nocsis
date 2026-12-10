import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/skeleton.dart';

/// カレンダーを共有する先
class ReaderAccount extends StatefulWidget {
  /// 読み込みが終わるまでは null
  final String? email;

  const ReaderAccount({super.key, required this.email});

  @override
  State<ReaderAccount> createState() => _ReaderAccountState();
}

class _ReaderAccountState extends State<ReaderAccount> {
  /// 出ている「コピーしました」。もう一度押しても、同じ知らせを消して出し直さない
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _notice;

  Future<void> _copy(String email) async {
    await Clipboard.setData(ClipboardData(text: email));
    if (!mounted || _notice != null) return;

    final notice = (ScaffoldMessenger.of(context)..hideCurrentSnackBar())
        .showSnackBar(const SnackBar(content: Text('サービスアカウントをコピーしました')));
    setState(() => _notice = notice);
    await notice.closed;
    if (!mounted) return;
    setState(() => _notice = null);
  }

  @override
  Widget build(BuildContext context) {
    final email = widget.email;

    return Row(
      spacing: 8,
      children: [
        Flexible(
          child: email == null
              ? const Skeleton(child: SkeletonBlock(width: 280))
              : SelectableText(email),
        ),
        IconButton(
          tooltip: _notice != null ? 'コピーしました' : 'サービスアカウントをコピー',
          onPressed: email == null ? null : () => _copy(email),
          icon: Icon(_notice != null ? Symbols.check : Symbols.content_copy),
        ),
      ],
    );
  }
}
