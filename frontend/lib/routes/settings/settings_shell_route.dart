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
    return TransitionPage(
      key: state.pageKey,
      transition: .forwardBackward,
      child: ProviderScope(
        overrides: [
          currentGroupIdProvider.overrideWithValue(
            state.pathParameters['groupId']!,
          ),
        ],
        child: SettingsLayout(child: navigator),
      ),
    );
  }
}
