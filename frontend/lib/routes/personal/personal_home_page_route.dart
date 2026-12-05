part of 'package:nocsis/routes/router.dart';

const personalHomePageRoute = TypedGoRoute<PersonalHomePageRoute>(
  path: PersonalHomePageRoute.path,
);

class PersonalHomePageRoute extends GoRouteData with $PersonalHomePageRoute {
  final String groupId;

  static const path = '/groups/:groupId';

  const PersonalHomePageRoute(this.groupId);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) {
    return TransitionPage(
      key: state.pageKey,
      transition: .topLevel,
      child: ProviderScope(
        overrides: [currentGroupIdProvider.overrideWithValue(groupId)],
        child: const MainView(),
      ),
    );
  }
}
