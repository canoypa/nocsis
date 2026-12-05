part of 'package:nocsis/routes/router.dart';

const groupShellRoute = TypedShellRoute<GroupShellRoute>(
  routes: [
    classroomPageRoute,
    consoleShellRoute,
    personalShellRoute,
    settingsShellRoute,
  ],
);

class GroupShellRoute extends ShellRouteData {
  const GroupShellRoute();

  @override
  Page<void> pageBuilder(
    BuildContext context,
    GoRouterState state,
    Widget navigator,
  ) {
    return TransitionPage(
      key: state.pageKey,
      transition: .topLevel,
      child: navigator,
    );
  }
}
