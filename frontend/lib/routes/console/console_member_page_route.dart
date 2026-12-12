part of 'package:nocsis/routes/router.dart';

const consoleMemberPageRoute = TypedGoRoute<ConsoleMemberPageRoute>(
  path: ConsoleMemberPageRoute.path,
  routes: [
    TypedGoRoute<AddTeacherDialogRoute>(path: AddTeacherDialogRoute.path),
    TypedGoRoute<EditTeacherDialogRoute>(path: EditTeacherDialogRoute.path),
  ],
);

class ConsoleMemberPageRoute extends GoRouteData with $ConsoleMemberPageRoute {
  static const path = '/groups/:groupId/console/member';

  final String groupId;

  const ConsoleMemberPageRoute(this.groupId);

  @override
  Future<bool> onExit(BuildContext context, GoRouterState state) =>
      settleBeforeExit(context);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) {
    return CustomTransitionPage(
      key: state.pageKey,
      child: ProviderScope(
        overrides: [currentGroupIdProvider.overrideWithValue(groupId)],
        child: const ConsoleMemberPage(),
      ),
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

class AddTeacherDialogRoute extends GoRouteData with $AddTeacherDialogRoute {
  static const path = 'teachers/new';

  // コンソールのナビやグループの切り替えにも幕を掛けるので、グループの Navigator に出す
  static final GlobalKey<NavigatorState> $parentNavigatorKey =
      groupNavigatorKey;

  final String groupId;

  const AddTeacherDialogRoute(this.groupId);

  @override
  Future<bool> onExit(BuildContext context, GoRouterState state) =>
      settleBeforeExit(context);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) {
    return DialogPage(
      key: state.pageKey,
      goParent: ConsoleMemberPageRoute(groupId).go,
      child: ProviderScope(
        overrides: [currentGroupIdProvider.overrideWithValue(groupId)],
        child: const AddTeacherDialog(),
      ),
    );
  }
}

class EditTeacherDialogRoute extends GoRouteData with $EditTeacherDialogRoute {
  static const path = 'teachers/:teacherId/edit';

  // コンソールのナビやグループの切り替えにも幕を掛けるので、グループの Navigator に出す
  static final GlobalKey<NavigatorState> $parentNavigatorKey =
      groupNavigatorKey;

  final String groupId;
  final String teacherId;

  const EditTeacherDialogRoute(this.groupId, this.teacherId);

  @override
  Future<bool> onExit(BuildContext context, GoRouterState state) =>
      settleBeforeExit(context);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) {
    return DialogPage(
      key: state.pageKey,
      goParent: ConsoleMemberPageRoute(groupId).go,
      child: ProviderScope(
        overrides: [currentGroupIdProvider.overrideWithValue(groupId)],
        child: EditTeacherDialog(teacherId: teacherId),
      ),
    );
  }
}
