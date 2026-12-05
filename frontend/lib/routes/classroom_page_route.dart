part of 'package:nocsis/routes/router.dart';

const classroomPageRoute = TypedGoRoute<ClassroomPageRoute>(
  path: ClassroomPageRoute.path,
);

class ClassroomPageRoute extends GoRouteData with $ClassroomPageRoute {
  static const path = '/groups/:groupId/classroom';

  final String groupId;

  const ClassroomPageRoute(this.groupId);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) {
    return TransitionPage(
      key: state.pageKey,
      transition: .topLevel,
      child: ProviderScope(
        overrides: [currentGroupIdProvider.overrideWithValue(groupId)],
        child: const ClassroomPage(),
      ),
    );
  }
}
