import 'package:material_ui/material_ui.dart';

/// M3 Expressive の segmented の一覧。項目を塗り、2dp の隙間で分ける。
/// 角は一覧の外側を 16dp、項目どうしが接する側を 4dp に丸める
class SegmentedList extends StatelessWidget {
  static const _gap = 2.0;
  static const _outer = Radius.circular(16);
  static const _inner = Radius.circular(4);

  final List<Widget> children;

  const SegmentedList({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    // M3 の項目の色は surface で、面と同じ色になって見分けられないので、一段濃い色で塗る
    final color = Theme.of(context).colorScheme.surfaceContainer;
    final last = children.length - 1;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: _gap,
      children: [
        for (final (index, child) in children.indexed)
          Material(
            // 項目が増減しても、キーの同じ項目の State を引き継ぐ
            key: child.key == null ? null : ValueKey(child.key),
            color: color,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.vertical(
                top: index == 0 ? _outer : _inner,
                bottom: index == last ? _outer : _inner,
              ),
            ),
            child: child,
          ),
      ],
    );
  }
}
