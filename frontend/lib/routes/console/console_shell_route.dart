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
    return CustomTransitionPage(
      key: state.pageKey,
      child: ProviderScope(
        overrides: [
          currentGroupIdProvider.overrideWithValue(
            state.pathParameters['groupId']!,
          ),
        ],
        child: ConsoleLayout(child: navigator),
      ),
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        // 下の画面が重なるときは、その画面と一緒に横へ送る
        return SharedAxisTransition(
          animation: kAlwaysCompleteAnimation,
          secondaryAnimation: secondaryAnimation,
          transitionType: SharedAxisTransitionType.horizontal,
          child: FadeThroughTransition(
            animation: animation,
            secondaryAnimation: kAlwaysDismissedAnimation,
            child: child,
          ),
        );
      },
    );
  }
}
