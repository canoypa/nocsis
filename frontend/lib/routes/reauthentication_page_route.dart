part of 'package:nocsis/routes/router.dart';

/// 開いた画面のダイアログより上に重ねるので、シェルの外に置く
@TypedGoRoute<ReauthenticationPageRoute>(path: ReauthenticationPageRoute.path)
class ReauthenticationPageRoute extends GoRouteData
    with $ReauthenticationPageRoute {
  static const path = '/reauthenticate';

  const ReauthenticationPageRoute();

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) {
    return TransitionPage(
      key: state.pageKey,
      transition: .topLevel,
      child: const ReauthenticationPage(),
    );
  }
}
