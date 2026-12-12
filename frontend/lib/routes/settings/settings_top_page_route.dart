part of 'package:nocsis/routes/router.dart';

const settingsTopPageRoute = TypedGoRoute<SettingsTopPageRoute>(
  path: SettingsTopPageRoute.path,
  routes: [
    TypedGoRoute<SettingsReauthenticationPageRoute>(path: 'reauthenticate'),
    TypedGoRoute<SettingsPasswordPageRoute>(
      path: 'password',
      routes: [
        TypedGoRoute<SettingsPasswordReauthenticationPageRoute>(
          path: 'reauthenticate',
        ),
      ],
    ),
    TypedGoRoute<SettingsEmailPageRoute>(
      path: 'email',
      routes: [
        TypedGoRoute<SettingsEmailReauthenticationPageRoute>(
          path: 'reauthenticate',
        ),
      ],
    ),
  ],
);

class SettingsPasswordPageRoute extends GoRouteData
    with $SettingsPasswordPageRoute {
  static final GlobalKey<NavigatorState> $parentNavigatorKey =
      groupNavigatorKey;

  final String groupId;

  const SettingsPasswordPageRoute(this.groupId);

  @override
  Future<bool> onExit(BuildContext context, GoRouterState state) =>
      settleBeforeExit(context);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      _settingsItemPage(state, const SettingsPasswordPage());
}

class SettingsEmailPageRoute extends GoRouteData with $SettingsEmailPageRoute {
  static final GlobalKey<NavigatorState> $parentNavigatorKey =
      groupNavigatorKey;

  final String groupId;

  const SettingsEmailPageRoute(this.groupId);

  @override
  Future<bool> onExit(BuildContext context, GoRouterState state) =>
      settleBeforeExit(context);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      _settingsItemPage(state, const SettingsEmailPage());
}

// 設定のアプリバーより上に重ねるので、グループの Navigator に出す
Page<void> _settingsItemPage(GoRouterState state, Widget page) =>
    CustomTransitionPage(
      key: state.pageKey,
      child: page,
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        return SharedAxisTransition(
          animation: animation,
          secondaryAnimation: secondaryAnimation,
          transitionType: SharedAxisTransitionType.horizontal,
          child: child,
        );
      },
    );

class SettingsTopPageRoute extends GoRouteData with $SettingsTopPageRoute {
  static const path = '/groups/:groupId/settings';

  final String groupId;

  const SettingsTopPageRoute(this.groupId);

  @override
  Future<bool> onExit(BuildContext context, GoRouterState state) =>
      settleBeforeExit(context);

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

// 本人確認は、それを求めた画面の子にする。下にその画面が残るので、戻ると入力したままの画面がある。
// 設定のアプリバーやナビより上に重ねるので、アプリ全体の Navigator に出す

class SettingsReauthenticationPageRoute extends GoRouteData
    with $SettingsReauthenticationPageRoute {
  static final GlobalKey<NavigatorState> $parentNavigatorKey = rootNavigatorKey;

  final String groupId;

  const SettingsReauthenticationPageRoute(this.groupId);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      _reauthenticationPage(state);
}

class SettingsPasswordReauthenticationPageRoute extends GoRouteData
    with $SettingsPasswordReauthenticationPageRoute {
  static final GlobalKey<NavigatorState> $parentNavigatorKey = rootNavigatorKey;

  final String groupId;

  const SettingsPasswordReauthenticationPageRoute(this.groupId);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      _reauthenticationPage(state);
}

class SettingsEmailReauthenticationPageRoute extends GoRouteData
    with $SettingsEmailReauthenticationPageRoute {
  static final GlobalKey<NavigatorState> $parentNavigatorKey = rootNavigatorKey;

  final String groupId;

  const SettingsEmailReauthenticationPageRoute(this.groupId);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      _reauthenticationPage(state);
}

Page<void> _reauthenticationPage(GoRouterState state) => CustomTransitionPage(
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
