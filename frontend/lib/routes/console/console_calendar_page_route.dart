part of 'package:nocsis/routes/router.dart';

const consoleCalendarPageRoute = TypedGoRoute<ConsoleCalendarPageRoute>(
  path: ConsoleCalendarPageRoute.path,
  routes: [
    TypedGoRoute<ConsoleCalendarIdPageRoute>(
      path: ConsoleCalendarIdPageRoute.path,
    ),
  ],
);

class ConsoleCalendarPageRoute extends GoRouteData
    with $ConsoleCalendarPageRoute {
  static const path = '/groups/:groupId/console/calendar';

  final String groupId;

  const ConsoleCalendarPageRoute(this.groupId);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) {
    return CustomTransitionPage(
      key: state.pageKey,
      child: ProviderScope(
        overrides: [currentGroupIdProvider.overrideWithValue(groupId)],
        child: const ConsoleCalendarPage(),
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

class ConsoleCalendarIdPageRoute extends GoRouteData
    with $ConsoleCalendarIdPageRoute {
  static const path = ':kind';

  // コンソールのナビやグループの切り替えより上に重ねるので、グループの Navigator に出す
  static final GlobalKey<NavigatorState> $parentNavigatorKey =
      groupNavigatorKey;

  final String groupId;
  final CalendarKind kind;

  const ConsoleCalendarIdPageRoute(this.groupId, this.kind);

  @override
  Future<bool> onExit(BuildContext context, GoRouterState state) =>
      settleBeforeExit(context);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) {
    return CustomTransitionPage(
      key: state.pageKey,
      child: ProviderScope(
        overrides: [currentGroupIdProvider.overrideWithValue(groupId)],
        child: CalendarIdPage(kind: kind),
      ),
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        return SharedAxisTransition(
          animation: animation,
          secondaryAnimation: secondaryAnimation,
          transitionType: SharedAxisTransitionType.horizontal,
          child: child,
        );
      },
    );
  }
}
