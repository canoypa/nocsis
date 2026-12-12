part of 'package:nocsis/routes/router.dart';

const consoleMemberPageRoute = TypedGoRoute<ConsoleMemberPageRoute>(
  path: ConsoleMemberPageRoute.path,
  routes: [
    TypedGoRoute<AddMemberDialogRoute>(path: AddMemberDialogRoute.path),
    TypedGoRoute<ImportMembersPageRoute>(path: ImportMembersPageRoute.path),
    TypedGoRoute<EditMemberDialogRoute>(path: EditMemberDialogRoute.path),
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

class AddMemberDialogRoute extends GoRouteData with $AddMemberDialogRoute {
  static const path = 'students/new';

  // コンソールのナビやグループの切り替えにも幕を掛けるので、グループの Navigator に出す
  static final GlobalKey<NavigatorState> $parentNavigatorKey =
      groupNavigatorKey;

  final String groupId;

  const AddMemberDialogRoute(this.groupId);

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
        child: const AddMemberDialog(),
      ),
    );
  }
}

class EditMemberDialogRoute extends GoRouteData with $EditMemberDialogRoute {
  static const path = 'students/:memberId/edit';

  // コンソールのナビやグループの切り替えにも幕を掛けるので、グループの Navigator に出す
  static final GlobalKey<NavigatorState> $parentNavigatorKey =
      groupNavigatorKey;

  final String groupId;
  final String memberId;

  const EditMemberDialogRoute(this.groupId, this.memberId);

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
        child: EditMemberDialog(memberId: memberId),
      ),
    );
  }
}

class ImportMembersPageRoute extends GoRouteData with $ImportMembersPageRoute {
  static const path = 'students/import';

  // コンソールのナビやグループの切り替えより上に重ねるので、グループの Navigator に出す
  static final GlobalKey<NavigatorState> $parentNavigatorKey =
      groupNavigatorKey;

  final String groupId;

  const ImportMembersPageRoute(this.groupId);

  @override
  Future<bool> onExit(BuildContext context, GoRouterState state) =>
      settleBeforeExit(context);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) {
    return CustomTransitionPage(
      key: state.pageKey,
      child: ProviderScope(
        overrides: [currentGroupIdProvider.overrideWithValue(groupId)],
        child: const ImportMembersPage(),
      ),
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        return SharedAxisTransition(
          animation: animation,
          secondaryAnimation: secondaryAnimation,
          transitionType: SharedAxisTransitionType.horizontal,
          child: child,
        );
      },
    );
  }
}
