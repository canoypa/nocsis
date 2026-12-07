import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/core/browser_history.dart';
import 'package:nocsis/core/stack_navigation.dart';
import 'package:nocsis/features/settings/reauthentication_redirect.dart';
import 'package:nocsis/routes/router.dart';

/// 開こうとしている間か。確かめる通信を待つ間に押し直されても、2枚開かない
var _opening = false;

/// 本人確認が要る項目の画面を開く。ログインから時間がたっていれば、先に本人確認の画面へ移り、
/// 確かめられたら開く。確かめずに戻ったら開かない
Future<void> openReauthenticatedItem(
  BuildContext context,
  User user,
  GoRouteData route,
) async {
  if (_opening) return;
  _opening = true;
  try {
    bool needed;
    try {
      needed = await needsReauthentication(user);
    } on FirebaseAuthException catch (error) {
      // 通信できずに確かめられないときは開く。変更が弾かれたら、その画面の上で本人確認を求める
      if (error.code != 'network-request-failed') rethrow;
      needed = false;
    }
    if (!context.mounted) return;
    if (needed && (!await reauthenticate(context) || !context.mounted)) return;
    // 閉じても Future が終わらないことがある (ブラウザの戻る) ので待たない
    unawaited(route.push<void>(context));
  } finally {
    _opening = false;
  }
}

/// 項目の画面を出て、設定の画面に戻る。直接開いて下に何もなければ、設定の画面へ移る
void leaveSettingsItem(BuildContext context) => leaveScreen(
  context,
  SettingsTopPageRoute(GoRouterState.of(context).pathParameters['groupId']!)
      .location,
);

/// 項目の画面にいても、設定の画面を飛ばして設定を出る。設定を積んで開いたなら開いた元へ、
/// そうでなければ [parent] へ
void leaveSettings(BuildContext context, String parent) {
  final router = GoRouter.of(context);
  final leaves = _leaves(router.routerDelegate.currentConfiguration.matches);
  // 設定に入ってから積んだ画面 (設定の画面と、その上の項目の画面)
  final stacked = <RouteMatchBase>[];
  var settingsStacked = false;
  for (final match in leaves.reversed) {
    if (match is! ImperativeRouteMatch) break;
    final path = match.matches.uri.path;
    if (!path.contains('/settings')) break;
    stacked.add(match);
    if (path.endsWith('/settings')) {
      settingsStacked = true;
      break;
    }
  }
  if (!settingsStacked) {
    router.go(parent);
    return;
  }
  // pop で閉じると閉じた形が新しい履歴に積まれるので、ブラウザでは履歴を戻して閉じる
  if (backInBrowserHistory(stacked.length)) return;
  // 続けて pop すると、2回目も閉じる前の同じ画面を閉じようとするので、まとめて外す
  router.restore(
    stacked.fold(
      router.routerDelegate.currentConfiguration,
      (list, match) => list.remove(match),
    ),
  );
}

List<RouteMatchBase> _leaves(List<RouteMatchBase> matches) => [
  for (final match in matches)
    if (match is ShellRouteMatch) ..._leaves(match.matches) else match,
];
