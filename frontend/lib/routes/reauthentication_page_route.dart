part of 'package:nocsis/routes/router.dart';

/// 開いた画面のダイアログより上に重ねるので、シェルの外に置く
@TypedGoRoute<ReauthenticationPageRoute>(path: ReauthenticationPageRoute.path)
class ReauthenticationPageRoute extends GoRouteData
    with $ReauthenticationPageRoute {
  static const path = '/reauthenticate';

  const ReauthenticationPageRoute();

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) {
    return CustomTransitionPage(
      key: state.pageKey,
      child: const ReauthenticationPage(),
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        return FadeThroughTransition(
          animation: animation,
          secondaryAnimation: secondaryAnimation,
          child: child,
        );
      },
    );
  }
}
