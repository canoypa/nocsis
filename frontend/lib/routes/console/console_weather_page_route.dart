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
  Page<void> buildPage(BuildContext context, GoRouterState state) {
    return TransitionPage(
      key: state.pageKey,
      transition: .topLevel,
      child: const ConsoleWeatherPage(),
    );
  }
}
