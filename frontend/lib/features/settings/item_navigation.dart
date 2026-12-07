import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/features/settings/reauthentication_redirect.dart';
import 'package:nocsis/routes/router.dart';

/// 本人確認が要る項目の画面を開く。ログインから時間がたっていれば、先に本人確認の画面へ移り、
/// 確かめられたら開く。確かめずに戻ったら開かない
Future<void> openReauthenticatedItem(
  BuildContext context,
  User user,
  GoRouteData route,
) async {
  bool needed;
  try {
    needed = await needsReauthentication(user);
  } catch (_) {
    // 確かめられないときは開く。変更が弾かれたら、その画面の上で本人確認を求める
    needed = false;
  }
  if (!context.mounted) return;
  if (needed && (!await reauthenticate(context) || !context.mounted)) return;
  // 閉じても Future が終わらないことがある (ブラウザの戻る) ので待たない
  unawaited(route.push<void>(context));
}

/// 項目の画面を出て、設定の画面に戻る。直接開いて下に何もなければ、設定の画面へ移る
void leaveSettingsItem(BuildContext context) {
  final router = GoRouter.of(context);
  if (router.canPop()) {
    router.pop();
  } else {
    SettingsTopPageRoute(GoRouterState.of(context).pathParameters['groupId']!)
        .go(context);
  }
}
