part of 'package:nocsis/routes/router.dart';

const consoleWeatherPageRoute = TypedGoRoute<ConsoleWeatherPageRoute>(
  path: ConsoleWeatherPageRoute.path,
);

class ConsoleWeatherPageRoute extends GoRouteData
    with $ConsoleWeatherPageRoute {
  static const path = '/groups/:groupId/console/weather';

  final String groupId;

  const ConsoleWeatherPageRoute(this.groupId);

  @override
  Future<bool> onExit(BuildContext context, GoRouterState state) =>
      settleBeforeExit(context);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) {
    return CustomTransitionPage(
      key: state.pageKey,
      child: ProviderScope(
        overrides: [currentGroupIdProvider.overrideWithValue(groupId)],
        child: const ConsoleWeatherPage(),
      ),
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
