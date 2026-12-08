part of 'package:nocsis/routes/router.dart';

const groupShellRoute = TypedShellRoute<GroupShellRoute>(
  routes: [
    classroomPageRoute,
    consoleShellRoute,
    personalShellRoute,
    settingsShellRoute,
  ],
);

final groupNavigatorKey = GlobalKey<NavigatorState>();

class GroupShellRoute extends ShellRouteData {
  static final GlobalKey<NavigatorState> $navigatorKey = groupNavigatorKey;

  const GroupShellRoute();

  @override
  Page<void> pageBuilder(
    BuildContext context,
    GoRouterState state,
    Widget navigator,
  ) {
    return CustomTransitionPage(
      key: state.pageKey,
      child: navigator,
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
