part of 'package:nocsis/routes/router.dart';

const consoleDisplaysPageRoute = TypedGoRoute<ConsoleDisplaysPageRoute>(
  path: ConsoleDisplaysPageRoute.path,
  routes: [
    TypedGoRoute<RegisterDisplayPageRoute>(path: RegisterDisplayPageRoute.path),
  ],
);

class ConsoleDisplaysPageRoute extends GoRouteData
    with $ConsoleDisplaysPageRoute {
  static const path = '/groups/:groupId/console/displays';

  final String groupId;

  const ConsoleDisplaysPageRoute(this.groupId);

  @override
  Future<bool> onExit(BuildContext context, GoRouterState state) =>
      settleBeforeExit(context);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) {
    return CustomTransitionPage(
      key: state.pageKey,
      child: ProviderScope(
        overrides: [currentGroupIdProvider.overrideWithValue(groupId)],
        child: const ConsoleDisplaysPage(),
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

class RegisterDisplayPageRoute extends GoRouteData
    with $RegisterDisplayPageRoute {
  static const path = 'register';

  // コンソールのナビやグループの切り替えより上に重ねるので、グループの Navigator に出す
  static final GlobalKey<NavigatorState> $parentNavigatorKey =
      groupNavigatorKey;

  final String groupId;

  /// 教室ディスプレイの QR コードから開いたときのコード
  final String? code;

  const RegisterDisplayPageRoute(this.groupId, {this.code});

  @override
  Future<bool> onExit(BuildContext context, GoRouterState state) =>
      settleBeforeExit(context);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) {
    return CustomTransitionPage(
      key: state.pageKey,
      child: ProviderScope(
        overrides: [currentGroupIdProvider.overrideWithValue(groupId)],
        child: RegisterDisplayPage(code: code),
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
