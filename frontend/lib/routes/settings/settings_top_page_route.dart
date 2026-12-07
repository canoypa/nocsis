part of 'package:nocsis/routes/router.dart';

const settingsTopPageRoute = TypedGoRoute<SettingsTopPageRoute>(
  path: SettingsTopPageRoute.path,
  routes: [
    TypedGoRoute<SettingsPasswordPageRoute>(path: 'password'),
    TypedGoRoute<SettingsEmailPageRoute>(path: 'email'),
  ],
);

class SettingsPasswordPageRoute extends GoRouteData
    with $SettingsPasswordPageRoute {
  final String groupId;

  const SettingsPasswordPageRoute(this.groupId);

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const SettingsPasswordPage();
}

class SettingsEmailPageRoute extends GoRouteData with $SettingsEmailPageRoute {
  final String groupId;

  const SettingsEmailPageRoute(this.groupId);

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const SettingsEmailPage();
}

class SettingsTopPageRoute extends GoRouteData with $SettingsTopPageRoute {
  static const path = '/groups/:groupId/settings';

  final String groupId;

  const SettingsTopPageRoute(this.groupId);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) {
    return CustomTransitionPage(
      key: state.pageKey,
      child: const SettingsTopPage(),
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
