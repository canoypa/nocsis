part of 'package:nocsis/routes/router.dart';

const consoleSlackPageRoute = TypedGoRoute<ConsoleSlackPageRoute>(
  path: ConsoleSlackPageRoute.path,
);

class ConsoleSlackPageRoute extends GoRouteData with $ConsoleSlackPageRoute {
  static const path = '/groups/:groupId/console/slack';

  final String groupId;

  const ConsoleSlackPageRoute(this.groupId);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) {
    return TransitionPage(
      key: state.pageKey,
      transition: .topLevel,
      child: const ConsoleSlackPage(),
    );
  }
}
