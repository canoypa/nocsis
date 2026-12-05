part of 'package:nocsis/routes/router.dart';

const consoleMemberPageRoute = TypedGoRoute<ConsoleMemberPageRoute>(
  path: ConsoleMemberPageRoute.path,
  routes: [
    TypedGoRoute<AddMemberDialogRoute>(path: AddMemberDialogRoute.path),
    TypedGoRoute<ImportMembersDialogRoute>(path: ImportMembersDialogRoute.path),
    TypedGoRoute<DeleteMembersDialogRoute>(path: DeleteMembersDialogRoute.path),
    TypedGoRoute<EditMemberDialogRoute>(path: EditMemberDialogRoute.path),
    TypedGoRoute<AddTeacherDialogRoute>(path: AddTeacherDialogRoute.path),
    TypedGoRoute<DeleteTeachersDialogRoute>(
      path: DeleteTeachersDialogRoute.path,
    ),
    TypedGoRoute<EditTeacherDialogRoute>(path: EditTeacherDialogRoute.path),
  ],
);

class ConsoleMemberPageRoute extends GoRouteData with $ConsoleMemberPageRoute {
  static const path = '/groups/:groupId/console/member';

  final String groupId;

  const ConsoleMemberPageRoute(this.groupId);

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

class AddMemberDialogRoute extends GoRouteData with $AddMemberDialogRoute {
  static const path = 'add';
  static final GlobalKey<NavigatorState> $parentNavigatorKey = rootNavigatorKey;

  final String groupId;

  const AddMemberDialogRoute(this.groupId);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) {
    return DialogPage(
      key: state.pageKey,
      builder: (_) => AddMemberDialog(groupId: groupId),
    );
  }
}

class ImportMembersDialogRoute extends GoRouteData
    with $ImportMembersDialogRoute {
  static const path = 'import';
  static final GlobalKey<NavigatorState> $parentNavigatorKey = rootNavigatorKey;

  final String groupId;

  const ImportMembersDialogRoute(this.groupId);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) {
    return DialogPage(
      key: state.pageKey,
      builder: (_) => ImportMembersDialog(groupId: groupId),
    );
  }
}

class DeleteMembersDialogRoute extends GoRouteData
    with $DeleteMembersDialogRoute {
  static const path = 'delete';
  static final GlobalKey<NavigatorState> $parentNavigatorKey = rootNavigatorKey;

  final String groupId;

  const DeleteMembersDialogRoute(this.groupId);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) {
    return DialogPage(
      key: state.pageKey,
      builder: (_) => DeleteMembersDialog(groupId: groupId),
    );
  }
}

class EditMemberDialogRoute extends GoRouteData with $EditMemberDialogRoute {
  static const path = ':memberId/edit';
  static final GlobalKey<NavigatorState> $parentNavigatorKey = rootNavigatorKey;

  final String groupId;
  final String memberId;

  const EditMemberDialogRoute(this.groupId, this.memberId);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) {
    return DialogPage(
      key: state.pageKey,
      builder: (_) => MemberBuilder(
        groupId: groupId,
        memberId: memberId,
        builder: (member) => EditMemberDialog(groupId: groupId, member: member),
      ),
    );
  }
}

class AddTeacherDialogRoute extends GoRouteData with $AddTeacherDialogRoute {
  static const path = 'teachers/add';
  static final GlobalKey<NavigatorState> $parentNavigatorKey = rootNavigatorKey;

  final String groupId;

  const AddTeacherDialogRoute(this.groupId);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) {
    return DialogPage(
      key: state.pageKey,
      builder: (_) => AddTeacherDialog(groupId: groupId),
    );
  }
}

class DeleteTeachersDialogRoute extends GoRouteData
    with $DeleteTeachersDialogRoute {
  static const path = 'teachers/delete';
  static final GlobalKey<NavigatorState> $parentNavigatorKey = rootNavigatorKey;

  final String groupId;

  const DeleteTeachersDialogRoute(this.groupId);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) {
    return DialogPage(
      key: state.pageKey,
      builder: (_) => DeleteTeachersDialog(groupId: groupId),
    );
  }
}

class EditTeacherDialogRoute extends GoRouteData with $EditTeacherDialogRoute {
  static const path = 'teachers/:teacherId/edit';
  static final GlobalKey<NavigatorState> $parentNavigatorKey = rootNavigatorKey;

  final String groupId;
  final String teacherId;

  const EditTeacherDialogRoute(this.groupId, this.teacherId);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) {
    return DialogPage(
      key: state.pageKey,
      builder: (_) => TeacherBuilder(
        groupId: groupId,
        teacherId: teacherId,
        builder: (teacher) =>
            EditTeacherDialog(groupId: groupId, teacher: teacher),
      ),
    );
  }
}
