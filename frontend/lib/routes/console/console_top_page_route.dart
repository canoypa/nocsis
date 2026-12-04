part of 'package:nocsis/routes/router.dart';

const consoleTopPageRoute = TypedGoRoute<ConsoleTopPageRoute>(
  path: ConsoleTopPageRoute.path,
);

class ConsoleTopPageRoute extends GoRouteData with $ConsoleTopPageRoute {
  static const path = '/groups/:groupId/console';

  final String groupId;

  const ConsoleTopPageRoute(this.groupId);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) {
    return CustomTransitionPage(
      key: state.pageKey,
      child: ProviderScope(
        overrides: [currentGroupIdProvider.overrideWithValue(groupId)],
        child: const ConsoleGroupPage(),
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
