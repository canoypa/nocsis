import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/floating_snack_bar_scope.dart';
import 'package:nocsis/core/window_size_class.dart';

/// 窓の左右の端から中身まで、と面と面の間の余白。
/// https://m3.material.io/foundations/layout/breakpoints の値
double paneMargin(BuildContext context) =>
    context.windowSizeClass < .medium ? 16 : 24;

/// 面の端から中身までの余白。M3 に定義はないので、広い画面ほど余白をとる
EdgeInsets paneContentPadding(BuildContext context) =>
    switch (context.windowSizeClass) {
      >= .large => const EdgeInsets.all(64),
      >= .medium => const EdgeInsets.all(24),
      _ => const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
    };

/// ナビゲーションと、その横に並べる面。compact では使わず、中身を背景にじかに置く
///
/// [children] には [Pane] を、幅を決める [SizedBox] や [Expanded] に包んで渡す
class Panes extends StatelessWidget {
  final Widget? navigation;
  final List<Widget> children;

  const Panes({super.key, this.navigation, required this.children});

  @override
  Widget build(BuildContext context) {
    final navigation = this.navigation;
    final margin = paneMargin(context);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ?navigation,
        Expanded(
          child: Padding(
            // M3 の図では、ナビゲーションのすぐ横から面を置く。
            // 上下は M3 に定義がないので、上はアプリバーに任せ、下は左右とそろえる
            padding: EdgeInsets.fromLTRB(
              navigation == null ? margin : 0,
              0,
              margin,
              margin,
            ),
            // 中で出した SnackBar を、ナビゲーションの前でなく面の下に出す (M3 Snackbar の Placement)
            child: FloatingSnackBarScope(
              child: ScaffoldMessenger(
                child: Scaffold(
                  backgroundColor: Colors.transparent,
                  body: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: margin,
                    children: children,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 中身を載せる、角の丸い面
class Pane extends StatelessWidget {
  final Widget child;

  const Pane({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.hardEdge,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: const BorderRadius.all(Radius.circular(28)),
      ),
      // 押したときの波紋を面の上に描く
      child: Material(type: MaterialType.transparency, child: child),
    );
  }
}

/// 面の中身を、余白を付けて縦にスクロールさせる。中身が短くても面の高さいっぱいを占める
class PaneScrollView extends StatelessWidget {
  final Widget child;

  const PaneScrollView({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          child: Container(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            padding: paneContentPadding(context),
            child: child,
          ),
        );
      },
    );
  }
}
