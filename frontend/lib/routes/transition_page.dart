import 'package:animations/animations.dart';
import 'package:material_ui/material_ui.dart';

/// M3 の transition patterns のうち、画面どうしを移るときの型
enum PageTransition {
  /// ナビで、関係のない画面どうしを移る。前の画面が消えきってから次が現れる
  topLevel,

  /// 1段下の画面を開き、戻るで閉じる。横に滑りながら入れ替わる
  forwardBackward,
}

/// ルートの画面を [transition] の型で出し入れする
class TransitionPage<T> extends Page<T> {
  final PageTransition transition;
  final Widget child;

  const TransitionPage({
    super.key,
    required this.transition,
    required this.child,
  });

  @override
  Route<T> createRoute(BuildContext context) => _TransitionPageRoute<T>(this);
}

class _TransitionPageRoute<T> extends PageRoute<T> {
  _TransitionPageRoute(TransitionPage<T> page) : super(settings: page);

  TransitionPage<T> get _page => settings as TransitionPage<T>;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 300);

  @override
  bool get maintainState => true;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => _page.child;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => switch (_page.transition) {
    .topLevel => FadeThroughTransition(
      animation: animation,
      secondaryAnimation: secondaryAnimation,
      child: child,
    ),
    .forwardBackward => SharedAxisTransition(
      animation: animation,
      secondaryAnimation: secondaryAnimation,
      transitionType: .horizontal,
      child: child,
    ),
  };

  // 下の画面は自分の型でなく、上に来た画面の型で退く。型の違う画面どうしでも、1つの動きになる
  @override
  DelegatedTransitionBuilder? get delegatedTransition =>
      switch (_page.transition) {
        .topLevel => _exitByFadeThrough,
        .forwardBackward => _exitBySharedAxis,
      };
}

Widget _exitByFadeThrough(
  BuildContext context,
  Animation<double> animation,
  Animation<double> secondaryAnimation,
  bool allowSnapshotting,
  Widget? child,
) => FadeThroughTransition(
  animation: kAlwaysCompleteAnimation,
  secondaryAnimation: secondaryAnimation,
  child: child,
);

Widget _exitBySharedAxis(
  BuildContext context,
  Animation<double> animation,
  Animation<double> secondaryAnimation,
  bool allowSnapshotting,
  Widget? child,
) => SharedAxisTransition(
  animation: kAlwaysCompleteAnimation,
  secondaryAnimation: secondaryAnimation,
  transitionType: .horizontal,
  child: child,
);
