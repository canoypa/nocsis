part of 'package:nocsis/routes/router.dart';

const settingsTopPageRoute = TypedGoRoute<SettingsTopPageRoute>(
  path: SettingsTopPageRoute.path,
  routes: [
    TypedGoRoute<ChangeEmailDialogRoute>(path: ChangeEmailDialogRoute.path),
    TypedGoRoute<ChangePasswordDialogRoute>(
      path: ChangePasswordDialogRoute.path,
    ),
    TypedGoRoute<ReplaceGoogleAccountDialogRoute>(
      path: ReplaceGoogleAccountDialogRoute.path,
    ),
    TypedGoRoute<ReauthenticationPageRoute>(
      path: ReauthenticationPageRoute.path,
    ),
  ],
);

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

class ChangeEmailDialogRoute extends GoRouteData with $ChangeEmailDialogRoute {
  static const path = 'email';
  static final GlobalKey<NavigatorState> $parentNavigatorKey = rootNavigatorKey;

  final String groupId;

  const ChangeEmailDialogRoute(this.groupId);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) {
    return DialogPage(
      key: state.pageKey,
      builder: (context) =>
          ChangeEmailDialog(onSubmit: () => closeDialog(context)),
    );
  }
}

class ChangePasswordDialogRoute extends GoRouteData
    with $ChangePasswordDialogRoute {
  static const path = 'password';
  static final GlobalKey<NavigatorState> $parentNavigatorKey = rootNavigatorKey;

  final String groupId;

  const ChangePasswordDialogRoute(this.groupId);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) {
    return DialogPage(
      key: state.pageKey,
      builder: (context) =>
          ChangePasswordDialog(onSubmit: () => closeDialog(context)),
    );
  }
}

class ReplaceGoogleAccountDialogRoute extends GoRouteData
    with $ReplaceGoogleAccountDialogRoute {
  static const path = 'google-account';
  static final GlobalKey<NavigatorState> $parentNavigatorKey = rootNavigatorKey;

  final String groupId;

  const ReplaceGoogleAccountDialogRoute(this.groupId);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) {
    return DialogPage(
      key: state.pageKey,
      builder: (_) => const ReplaceGoogleAccountDialog(),
    );
  }
}

class ReauthenticationPageRoute extends GoRouteData
    with $ReauthenticationPageRoute {
  static const path = 'reauthenticate';
  static final GlobalKey<NavigatorState> $parentNavigatorKey = rootNavigatorKey;

  final String groupId;

  /// ログインし直せたあとに移る先。なければ開いた画面に戻る
  final Uri? continueUri;

  const ReauthenticationPageRoute(this.groupId, {this.continueUri});

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) {
    // アプリの外へは移らない
    final continueUri = this.continueUri;
    final internal =
        continueUri != null &&
        !continueUri.hasScheme &&
        !continueUri.hasAuthority;
    return CustomTransitionPage(
      key: state.pageKey,
      child: ReauthenticationPage(continueUri: internal ? continueUri : null),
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
