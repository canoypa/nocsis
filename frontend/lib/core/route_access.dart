import 'package:nocsis/generated/api_client/api.enums.swagger.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/providers/me.dart';
import 'package:nocsis/routes/router.dart';

/// ルートが誰に開けるか。宣言はパスの階層で受け継ぐ。子は親の宣言に条件を足す
/// ことしかできず、親より緩めることはできない
sealed class RouteAccess {
  const RouteAccess();
}

/// ログインしていなくても開ける
class PublicAccess extends RouteAccess {
  const PublicAccess();
}

/// ログインしていれば開ける
class SignedInAccess extends RouteAccess {
  const SignedInAccess();
}

/// URL のグループに対して、このうち1つでも持っていれば開ける。画面が行う操作を並べる
class GroupAccess extends RouteAccess {
  final Set<Permission> anyOf;

  const GroupAccess(this.anyOf);
}

const _updateGroup = {Permission.groupUpdate};
const _manageMembers = {
  Permission.memberCreate,
  Permission.memberUpdate,
  Permission.memberDelete,
};

/// キーは go_router のルートのパス（`:groupId` のようなパラメータを含む形）
const routeAccess = <String, RouteAccess>{
  LoginPageRoute.path: PublicAccess(),
  TopPageRoute.path: SignedInAccess(),
  LicensesPageRoute.path: PublicAccess(),
  // 端末はこの画面で匿名サインインする
  DisplayPageRoute.path: PublicAccess(),
  // 開いたらグループの登録の画面へ移る
  DisplayRegisterPageRoute.path: SignedInAccess(),
  PersonalHomePageRoute.path: GroupAccess({Permission.groupRead}),
  ConsoleTopPageRoute.path: GroupAccess({..._updateGroup, ..._manageMembers}),
  ConsoleMemberPageRoute.path: GroupAccess(_manageMembers),
  '${ConsoleMemberPageRoute.path}/${AddMemberDialogRoute.path}': GroupAccess({
    Permission.memberCreate,
  }),
  '${ConsoleMemberPageRoute.path}/${ImportMembersPageRoute.path}': GroupAccess({
    Permission.memberCreate,
  }),
  '${ConsoleMemberPageRoute.path}/${EditMemberDialogRoute.path}': GroupAccess({
    Permission.memberUpdate,
  }),
  '${ConsoleMemberPageRoute.path}/${AddTeacherDialogRoute.path}': GroupAccess({
    Permission.memberCreate,
  }),
  '${ConsoleMemberPageRoute.path}/${EditTeacherDialogRoute.path}': GroupAccess({
    Permission.memberUpdate,
  }),
  ConsoleCalendarPageRoute.path: GroupAccess(_updateGroup),
  // 日直の予定にメンバーの名前を出す
  ConsoleDayDutyPageRoute.path: GroupAccess({
    ..._updateGroup,
    Permission.memberRead,
  }),
  '${ConsoleDayDutyPageRoute.path}/${DaydutyNoDutyDaysPageRoute.path}':
      GroupAccess(_updateGroup),
  '${ConsoleDayDutyPageRoute.path}/${DaydutyExclusionsPageRoute.path}':
      GroupAccess(_updateGroup),
  '${ConsoleDayDutyPageRoute.path}/${DaydutySwapDialogRoute.path}': GroupAccess(
    _updateGroup,
  ),
  ConsoleWeatherPageRoute.path: GroupAccess(_updateGroup),
  ConsoleSlackPageRoute.path: GroupAccess(_updateGroup),
  ConsoleDisplaysPageRoute.path: GroupAccess({
    Permission.roleBindingRead,
    Permission.roleBindingCreate,
    Permission.roleBindingDelete,
    Permission.displayUpdate,
  }),
  '${ConsoleDisplaysPageRoute.path}/${RegisterDisplayPageRoute.path}':
      GroupAccess({Permission.roleBindingCreate}),
  '${ConsoleDisplaysPageRoute.path}/${RenameDisplayDialogRoute.path}':
      GroupAccess({Permission.displayUpdate}),
  // 日直にメンバーの名前を出す
  ClassroomPageRoute.path: GroupAccess({Permission.memberRead}),
};

/// パスとその祖先に付いた宣言。`/groups/:groupId/console` なら
/// `/groups`、`/groups/:groupId`、`/groups/:groupId/console` の順に見る
List<RouteAccess> declarationsFor(String path) {
  if (path == '/') {
    return [?routeAccess['/']];
  }

  final segments = path.split('/').where((s) => s.isNotEmpty).toList();

  return [
    for (var i = 1; i <= segments.length; i++)
      ?routeAccess['/${segments.take(i).join('/')}'],
  ];
}

/// ログインしていなくても開けるか。宣言の無いパスは開けない側に倒す
bool isPublic(String path) {
  final declarations = declarationsFor(path);

  return declarations.isNotEmpty &&
      declarations.every((d) => d is PublicAccess);
}

/// URL のグループの権限を見る必要があるか
bool needsGroupPermissions(String path) =>
    declarationsFor(path).any((d) => d is GroupAccess);

/// ログイン済みの相手が開けるか。宣言の無いパスは開けない
bool canOpen(String path, Set<Permission> granted) {
  final declarations = declarationsFor(path);

  return declarations.isNotEmpty &&
      declarations.every(
        (declaration) => switch (declaration) {
          PublicAccess() || SignedInAccess() => true,
          GroupAccess(:final anyOf) => anyOf.any(granted.contains),
        },
      );
}

/// そのグループで教室ディスプレイの登録の画面を開けるか
bool canRegisterDisplay(Me me, String groupId) => canOpen(
  '${ConsoleDisplaysPageRoute.path}/${RegisterDisplayPageRoute.path}',
  permissionsIn(me, groupId),
);
