part of 'package:nocsis/routes/router.dart';

const consoleSlackPageRoute = TypedGoRoute<ConsoleSlackPageRoute>(
  path: ConsoleSlackPageRoute.path,
  routes: [
    TypedGoRoute<SlackTokenPageRoute>(path: SlackTokenPageRoute.path),
    TypedGoRoute<SlackChannelPageRoute>(path: SlackChannelPageRoute.path),
  ],
);

class ConsoleSlackPageRoute extends GoRouteData with $ConsoleSlackPageRoute {
  static const path = '/groups/:groupId/console/slack';

  final String groupId;

  const ConsoleSlackPageRoute(this.groupId);

  @override
  Future<bool> onExit(BuildContext context, GoRouterState state) =>
      settleBeforeExit(context);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) {
    return CustomTransitionPage(
      key: state.pageKey,
      child: ProviderScope(
        overrides: [currentGroupIdProvider.overrideWithValue(groupId)],
        child: const ConsoleSlackPage(),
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

class SlackTokenPageRoute extends GoRouteData with $SlackTokenPageRoute {
  static const path = 'token';

  // コンソールのナビやグループの切り替えより上に重ねるので、グループの Navigator に出す
  static final GlobalKey<NavigatorState> $parentNavigatorKey =
      groupNavigatorKey;

  final String groupId;

  /// 登録しているトークンを変えるか。見出しだけが変わる
  final bool change;

  const SlackTokenPageRoute(this.groupId, {this.change = false});

  @override
  Future<bool> onExit(BuildContext context, GoRouterState state) =>
      settleBeforeExit(context);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) {
    return CustomTransitionPage(
      key: state.pageKey,
      child: ProviderScope(
        overrides: [currentGroupIdProvider.overrideWithValue(groupId)],
        child: SlackTokenPage(change: change),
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

class SlackChannelPageRoute extends GoRouteData with $SlackChannelPageRoute {
  static const path = 'channel';

  // コンソールのナビやグループの切り替えより上に重ねるので、グループの Navigator に出す
  static final GlobalKey<NavigatorState> $parentNavigatorKey =
      groupNavigatorKey;

  final String groupId;

  const SlackChannelPageRoute(this.groupId);

  @override
  Future<bool> onExit(BuildContext context, GoRouterState state) =>
      settleBeforeExit(context);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) {
    return CustomTransitionPage(
      key: state.pageKey,
      child: ProviderScope(
        overrides: [currentGroupIdProvider.overrideWithValue(groupId)],
        child: const SlackChannelPage(),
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
