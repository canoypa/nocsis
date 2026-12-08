part of 'package:nocsis/routes/router.dart';

const settingsShellRoute = TypedShellRoute<SettingsShellRoute>(
  routes: [settingsTopPageRoute],
);

class SettingsShellRoute extends ShellRouteData {
  const SettingsShellRoute();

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
        child: SettingsLayout(child: navigator),
      ),
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        // 項目の画面が重なるときは、その画面と一緒に横へ送る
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
