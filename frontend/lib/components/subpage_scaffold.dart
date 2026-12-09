import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/panes.dart';
import 'package:nocsis/core/window_size_class.dart';

/// 一覧から開く下の画面。親の画面と同じ部品のアプリバーと面で出し、← で一覧へ戻る。
/// 画面の題は本文の見出しに出し、ナビやグループの切り替えは出さない
class SubpageScaffold extends StatefulWidget {
  final VoidCallback onBack;
  final Widget child;

  const SubpageScaffold({super.key, required this.onBack, required this.child});

  @override
  State<SubpageScaffold> createState() => _SubpageScaffoldState();
}

class _SubpageScaffoldState extends State<SubpageScaffold> {
  final _childKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final child = KeyedSubtree(key: _childKey, child: widget.child);
    final colorScheme = Theme.of(context).colorScheme;
    final compact = context.windowSizeClass < .medium;
    final background = compact
        ? colorScheme.surface
        : colorScheme.surfaceContainer;

    return Scaffold(
      backgroundColor: background,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Symbols.arrow_back),
          tooltip: '戻る',
          onPressed: widget.onBack,
        ),
        backgroundColor: background,
        surfaceTintColor: background,
      ),
      body: compact
          ? PaneScrollView(child: child)
          : Panes(
              children: [
                Expanded(
                  child: Pane(child: PaneScrollView(child: child)),
                ),
              ],
            ),
    );
  }
}
