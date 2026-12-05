import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/routes/router.dart';

Uri _displayUrl() => Uri.base.resolve(const DisplayPageRoute().location);

/// 別の端末で読んで打ち込む URL なので、ブラウザが補う https:// は見せない。
/// http は補われないので、そのまま見せる
@visibleForTesting
String typedDisplayUrl(Uri url) =>
    url.isScheme('https') ? '${url.authority}${url.path}' : url.toString();

class DisplayUrl extends StatefulWidget {
  const DisplayUrl({super.key});

  @override
  State<DisplayUrl> createState() => _DisplayUrlState();
}

class _DisplayUrlState extends State<DisplayUrl> {
  bool _copied = false;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _displayUrl().toString()));
    if (!mounted) return;

    setState(() => _copied = true);
    final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    // Web では自動で消える SnackBar だけでは届かない人がいるので、ボタンの側でも
    // 同じことを知らせる (M3 Snackbar の Accessibility)。戻すのは SnackBar が消えるとき
    await messenger
        .showSnackBar(const SnackBar(content: Text('URL をコピーしました')))
        .closed;
    if (!mounted) return;
    setState(() => _copied = false);
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Row(
      children: [
        Flexible(
          child: SelectableText(
            typedDisplayUrl(_displayUrl()),
            style: textTheme.bodyLarge,
          ),
        ),
        IconButton(
          tooltip: _copied ? 'コピーしました' : 'URL をコピー',
          onPressed: _copy,
          icon: Icon(_copied ? Symbols.check : Symbols.content_copy),
        ),
      ],
    );
  }
}
