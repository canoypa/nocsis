import 'dart:async';

import 'package:animations/animations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nocsis/core/pending_operations_exit.dart';
import 'package:nocsis/core/route_access.dart';
import 'package:nocsis/routes/dialog_page.dart';
import 'package:nocsis/core/window_size_class.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/features/classroom/page.dart';
import 'package:nocsis/features/console/calendar/calendar_id/page.dart';
import 'package:nocsis/features/console/calendar/calendar_kind.dart';
import 'package:nocsis/features/console/calendar/page.dart';
import 'package:nocsis/components/basic_dialog.dart';
import 'package:nocsis/components/problem_notice.dart';
import 'package:nocsis/features/console/dayduty/page.dart';
import 'package:nocsis/features/console/dayduty/schedule_provider.dart';
import 'package:nocsis/features/console/dayduty/swap_dialog.dart';
import 'package:nocsis/features/console/dayduty/rules/rule_form_page.dart';
import 'package:nocsis/features/console/dayduty/rules/rule_kind.dart';
import 'package:nocsis/features/console/dayduty/rules/rules_page.dart';
import 'package:nocsis/features/console/displays/page.dart';
import 'package:nocsis/features/console/displays/register/page.dart';
import 'package:nocsis/features/console/displays/rename_dialog.dart';
import 'package:nocsis/features/console/group/page.dart';
import 'package:nocsis/features/console/layout.dart';
import 'package:nocsis/features/console/members/add_member_dialog.dart';
import 'package:nocsis/features/console/members/add_teacher_dialog.dart';
import 'package:nocsis/features/console/members/edit_member_dialog.dart';
import 'package:nocsis/features/console/members/edit_teacher_dialog.dart';
import 'package:nocsis/features/console/members/import_members/page.dart';
import 'package:nocsis/features/console/members/page.dart';
import 'package:nocsis/features/console/slack/page.dart';
import 'package:nocsis/features/console/slack/channel/page.dart';
import 'package:nocsis/features/console/slack/token/page.dart';
import 'package:nocsis/features/console/weather/page.dart';
import 'package:nocsis/features/display/pairing/page.dart';
import 'package:nocsis/features/licenses/page.dart';
import 'package:nocsis/features/login/page.dart';
import 'package:nocsis/features/personal/events/page.dart';
import 'package:nocsis/features/reauthentication/page.dart';
import 'package:nocsis/features/settings/password/page.dart';
import 'package:nocsis/features/settings/email/page.dart';
import 'package:nocsis/features/personal/home/page.dart';
import 'package:nocsis/features/personal/layout.dart';
import 'package:nocsis/features/no_group/page.dart';
import 'package:nocsis/features/not_found/page.dart';
import 'package:nocsis/features/settings/page.dart';
import 'package:nocsis/features/settings/layout.dart';
import 'package:nocsis/providers/auth.dart';
import 'package:nocsis/providers/current_group_id.dart';
import 'package:nocsis/providers/firebase.dart';
import 'package:nocsis/providers/me.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shared_preferences/shared_preferences.dart';

part 'classroom_page_route.dart';
part 'console/console_calendar_page_route.dart';
part 'console/console_day_duty_page_route.dart';
part 'console/console_displays_page_route.dart';
part 'console/console_member_page_route.dart';
part 'console/console_shell_route.dart';
part 'console/console_slack_page_route.dart';
part 'console/console_top_page_route.dart';
part 'console/console_weather_page_route.dart';
part 'display_page_route.dart';
part 'group/group_shell_route.dart';
part 'licenses_page_route.dart';
part 'login_page_route.dart';
part 'personal/personal_events_page_route.dart';
part 'personal/personal_home_page_route.dart';
part 'personal/personal_shell_route.dart';
part 'router.g.dart';
part 'settings/settings_shell_route.dart';
part 'settings/settings_top_page_route.dart';
part 'top_page_route.dart';

final rootNavigatorKey = GlobalKey<NavigatorState>();

@TypedShellRoute<AppShell>(
  routes: [
    displayPageRoute,
    displayRegisterPageRoute,
    groupShellRoute,
    licensesPageRoute,
    loginPageRoute,
    topPageRoute,
  ],
)
class AppShell extends ShellRouteData {
  @override
  Widget builder(BuildContext context, GoRouterState state, Widget navigator) {
    return navigator;
  }
}

/// redirect から投げると、go_router が URL をそのままにエラー画面を出す
class _PageNotFound implements Exception {
  const _PageNotFound();
}

class _RouterRefresher extends ChangeNotifier {
  void refresh() {
    notifyListeners();
  }
}

@riverpod
GoRouter router(Ref ref) {
  final refresher = _RouterRefresher();
  ref.listen(authProvider, (_, _) => refresher.refresh());

  // 読む画面が無いと meProvider は取得中に破棄され得るので、読み終わるまで購読しておく。
  // 読めたら次のフレームまで持つ。これから開く画面が同じ値を使え、権限で出し分ける部品が遅れて現れない
  Future<Me> readMe(String uid) async {
    final subscription = ref.listen(meProvider(uid), (_, _) {});
    try {
      final me = await ref.read(meProvider(uid).future);
      WidgetsBinding.instance.addPostFrameCallback((_) => subscription.close());
      return me;
    } catch (_) {
      subscription.close();
      rethrow;
    }
  }

  Future<String?> redirectFromTopPage(Uri uri) async {
    if (uri.path != '/') {
      return null;
    }

    final sharedPreferences = await SharedPreferences.getInstance();
    final groupId = sharedPreferences.getString('latest_group_id');

    if (groupId != null) {
      return PersonalHomePageRoute(groupId).location;
    }

    final uid = ref.read(firebaseAuthProvider).currentUser?.uid;
    if (uid == null) {
      return null;
    }

    final me = await readMe(uid);
    if (me.memberships.isEmpty) {
      return null;
    }

    final firstGroupId = me.memberships.first.group.id;

    sharedPreferences.setString('latest_group_id', firstGroupId);

    return PersonalHomePageRoute(firstGroupId).location;
  }

  Future<String?> redirectNotLoggedInUser(GoRouterState state) async {
    final currentUser = ref.read(firebaseAuthProvider).currentUser;
    final sharedPreferences = await SharedPreferences.getInstance();

    if (currentUser != null) {
      if (!currentUser.isAnonymous) {
        await sharedPreferences.remove(displayDeviceKey);
      }
      return null;
    }

    if (isPublic(state.fullPath ?? '')) {
      return null;
    }

    // 登録を解除された端末はアカウントごと消え、サインアウトされる。ログイン画面に
    // 出しても教室には操作する人がいないので、また登録を待つ画面に戻す
    if (sharedPreferences.getBool(displayDeviceKey) ?? false) {
      return DisplayPageRoute.path;
    }

    final continueUri = state.uri.toString() == "/" ? null : state.uri;
    return LoginPageRoute(continueUri: continueUri).location;
  }

  /// 端末の匿名アカウントは、登録を待つ画面と教室の画面に留める
  Future<String?> redirectDevice(GoRouterState state) async {
    final currentUser = ref.read(firebaseAuthProvider).currentUser;
    final path = state.fullPath;
    if (currentUser == null || !currentUser.isAnonymous || path == null) {
      return null;
    }

    const deviceRoutes = {
      DisplayPageRoute.path,
      ClassroomPageRoute.path,
      // 人のアカウントでログインし直せるようにする
      LoginPageRoute.path,
      LicensesPageRoute.path,
    };
    if (deviceRoutes.contains(path)) {
      return null;
    }

    // 待ち受けを開いたことのあるスマートフォンでも、読み取った QR から登録できるようにする
    if (path == DisplayRegisterPageRoute.path) {
      return LoginPageRoute(continueUri: state.uri).location;
    }

    try {
      final groupId = (await readMe(currentUser.uid))
          .memberships
          .firstOrNull
          ?.group
          .id;

      return groupId == null
          ? DisplayPageRoute.path
          : ClassroomPageRoute(groupId).location;
    } catch (_) {
      ref.invalidate(meProvider(currentUser.uid));
      // 止めると、登録済みの端末が通信の回復を待てない
      final sharedPreferences = await SharedPreferences.getInstance();
      final groupId = sharedPreferences.getString('latest_group_id');

      return groupId == null
          ? DisplayPageRoute.path
          : ClassroomPageRoute(groupId).location;
    }
  }

  Future<String?> redirectLoggedInUser(GoRouterState state) async {
    final currentUser = ref.read(firebaseAuthProvider).currentUser;
    // 端末の匿名アカウントのままでも、人のアカウントでログインし直せるようにする
    final isLoggedIn = currentUser != null && !currentUser.isAnonymous;

    if (!isLoggedIn || state.matchedLocation != LoginPageRoute().location) {
      return null;
    }

    final continueUri = Uri.tryParse(
      state.uri.queryParameters["continue-uri"] ?? "/",
    );

    if (continueUri == null) {
      return "/";
    }

    return await redirectFromTopPage(continueUri) ?? continueUri.toString();
  }

  /// 教室ディスプレイの QR コードはグループを知らないので、最後に開いたグループ、
  /// 無ければ登録できる最初のグループの登録の画面へ送る
  Future<String?> redirectDisplayRegister(GoRouterState state) async {
    final uid = ref.read(firebaseAuthProvider).currentUser?.uid;
    if (state.fullPath != DisplayRegisterPageRoute.path || uid == null) {
      return null;
    }

    // 6桁でないコードを渡すと、QR コードから開いた画面になり、登録できないまま止まる
    final code = switch (state.uri.queryParameters['code']) {
      final code? when RegExp(r'^\d{6}$').hasMatch(code) => code,
      _ => null,
    };
    final sharedPreferences = await SharedPreferences.getInstance();
    final latestGroupId = sharedPreferences.getString('latest_group_id');

    List<String> registrableGroupIds(Me me) => [
      for (final membership in me.memberships)
        if (canRegisterDisplay(me, membership.group.id)) membership.group.id,
    ];

    String? groupId;
    try {
      var groupIds = registrableGroupIds(await readMe(uid));
      if (groupIds.isEmpty) {
        // 後から管理者にされた直後かもしれないので、一度だけ取り直す
        ref.invalidate(meProvider(uid));
        groupIds = registrableGroupIds(await readMe(uid));
      }
      groupId = groupIds.contains(latestGroupId)
          ? latestGroupId
          : groupIds.firstOrNull;
    } catch (_) {
      // 読み取ったコードを捨てないよう、最後に開いたグループへ送る。開けるかは次の判定が見る
      ref.invalidate(meProvider(uid));
      groupId = latestGroupId;
    }

    if (groupId == null) {
      throw const _PageNotFound();
    }
    return RegisterDisplayPageRoute(groupId, code: code).location;
  }

  /// [routeAccess] の宣言を満たさないルートは、URL を変えずにその場で 404 を出す
  Future<String?> redirectByAccess(GoRouterState state) async {
    final path = state.fullPath;
    // どのルートにも当たらない URL は go_router のエラー画面が出す
    if (path == null) {
      return null;
    }

    if (declarationsFor(path).isEmpty) {
      throw const _PageNotFound();
    }

    final uid = ref.read(firebaseAuthProvider).currentUser?.uid;
    final groupId = state.pathParameters['groupId'];
    if (!needsGroupPermissions(path) || uid == null || groupId == null) {
      return null;
    }

    try {
      var granted = permissionsIn(await readMe(uid), groupId);

      if (!canOpen(path, granted)) {
        // 後からグループに追加された直後かもしれないので、一度だけ取り直す
        ref.invalidate(meProvider(uid));
        granted = permissionsIn(await readMe(uid), groupId);
      }

      if (canOpen(path, granted)) {
        return null;
      }
    } catch (_) {
      // 取れないときは通す。止めても守れるもの（画面の API はサーバが判定する）は無く、
      // 止めると教室の画面が通信の回復を待てない。次の遷移で取り直す
      ref.invalidate(meProvider(uid));
      return null;
    }

    // 開けないグループを覚えていると、トップからまたそこへ飛ばされ続ける
    final sharedPreferences = await SharedPreferences.getInstance();
    if (sharedPreferences.getString('latest_group_id') == groupId) {
      await sharedPreferences.remove('latest_group_id');
    }

    if (ref.read(firebaseAuthProvider).currentUser?.isAnonymous ?? false) {
      return DisplayPageRoute.path;
    }

    // 権限が無いことと、グループの存在を区別しない
    throw const _PageNotFound();
  }

  return GoRouter(
    navigatorKey: rootNavigatorKey,
    routes: $appRoutes,
    refreshListenable: refresher,
    // redirect で投げた例外もここに来る。どれも開けるページが無いという意味なので 404 に寄せる
    errorBuilder: (context, state) => const ErrorPage(),
    redirect: (context, state) async {
      return await redirectNotLoggedInUser(state) ??
          await redirectDevice(state) ??
          await redirectLoggedInUser(state) ??
          await redirectFromTopPage(state.uri) ??
          await redirectDisplayRegister(state) ??
          await redirectByAccess(state);
    },
  );
}
