part of 'package:nocsis/routes/router.dart';

const personalShellRoute = TypedShellRoute<PersonalShellRoute>(
  routes: [personalHomePageRoute, personalEventsPageRoute],
);

class PersonalShellRoute extends ShellRouteData {
  const PersonalShellRoute();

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
        child: MainPage(navigationState: state, child: navigator),
      ),
    );
  }
}
