part of 'package:nocsis/routes/router.dart';

const personalEventsPageRoute = TypedGoRoute<PersonalEventsPageRoute>(
  path: PersonalEventsPageRoute.path,
);

class PersonalEventsPageRoute extends GoRouteData
    with $PersonalEventsPageRoute {
  final String groupId;

  static const path = '/groups/:groupId/events';

  const PersonalEventsPageRoute(this.groupId);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) {
    return TransitionPage(
      key: state.pageKey,
      transition: .topLevel,
      child: ProviderScope(
        overrides: [currentGroupIdProvider.overrideWithValue(groupId)],
        child: const EventsView(),
      ),
    );
  }
}
