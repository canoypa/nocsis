part of 'package:nocsis/routes/router.dart';

const consoleShellRoute = TypedShellRoute<ConsoleShellRoute>(
  routes: [
    consoleTopPageRoute,
    consoleMemberPageRoute,
    consoleCalendarPageRoute,
    consoleDayDutyPageRoute,
    consoleWeatherPageRoute,
    consoleSlackPageRoute,
    consoleDisplaysPageRoute,
  ],
);

class ConsoleShellRoute extends ShellRouteData {
  const ConsoleShellRoute();

  @override
  Page<void> pageBuilder(
    BuildContext context,
    GoRouterState state,
    Widget navigator,
  ) {
    return TransitionPage(
      key: state.pageKey,
      transition: .topLevel,
      child: ProviderScope(
        overrides: [
          currentGroupIdProvider.overrideWithValue(
            state.pathParameters['groupId']!,
          ),
        ],
        child: ConsoleLayout(child: navigator),
      ),
    );
  }
}
