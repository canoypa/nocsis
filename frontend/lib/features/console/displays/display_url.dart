import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/routes/router.dart';

Uri _displayUrl() => Uri.base.resolve(const DisplayPageRoute().location);

/// 別の端末で読んで打ち込む URL なので、ブラウザが補う https:// は見せない
String _withoutScheme(Uri url) => '${url.authority}${url.path}';

class DisplayUrl extends StatelessWidget {
  const DisplayUrl({super.key});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Row(
      children: [
        Flexible(
          child: SelectableText(
            _withoutScheme(_displayUrl()),
            style: textTheme.bodyLarge,
            maxLines: 1,
          ),
        ),
        IconButton(
          tooltip: 'URL をコピー',
          onPressed: () => _copyDisplayUrl(context),
          icon: const Icon(Symbols.content_copy),
        ),
      ],
    );
  }
}

Future<void> _copyDisplayUrl(BuildContext context) async {
  await Clipboard.setData(ClipboardData(text: _displayUrl().toString()));
  if (!context.mounted) return;

  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(const SnackBar(content: Text('URL をコピーしました')));
}
