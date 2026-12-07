import 'package:firebase_auth/firebase_auth.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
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
    route.go(context);
  } finally {
    _opening = false;
  }
}

/// 項目の画面を出て、URL の親の設定の画面に戻る
void leaveSettingsItem(BuildContext context) {
  final router = GoRouter.of(context);
  if (router.canPop()) {
    router.pop();
  } else {
    SettingsTopPageRoute(GoRouterState.of(context).pathParameters['groupId']!)
        .go(context);
  }
}
