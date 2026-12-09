import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/core/in_app_navigation.dart';
import 'package:nocsis/features/reauthentication/page.dart';
import 'package:nocsis/providers/reauthentication.dart';
import 'package:nocsis/routes/router.dart';

/// backend と Firebase が再認証を求めるまでの時間 (5 分) より少し短くして、入ったあとに弾かれにくくする
const _recentLogin = Duration(minutes: 4);

/// ログインしてから、再認証を求められる時間がたっているか。
/// 端末の時計はずれていることがあるので、取り直したトークンの発行時刻 (サーバーの時計) と比べる
Future<bool> needsReauthentication(User user) async {
  final token = await user.getIdTokenResult(true);
  final issuedAt = token.issuedAtTime;
  final authTime = token.authTime;
  return issuedAt == null ||
      authTime == null ||
      issuedAt.difference(authTime) >= _recentLogin;
}

/// 今の画面の上に本人確認の画面を開き、戻ってきたら、確かめられたかを返す
Future<bool> reauthenticate(BuildContext context) async {
  final router = GoRouter.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  final before = container.read(reauthenticationProvider);
  final openCount = ReauthenticationPage.openCount;

  // go には閉じるのを待つ手段が無いので、画面が片付くのを見る。
  // 閉じる動きの途中で次の画面を開くと、片付くときにログインのフォーム (AutofillGroup) が入力の
  // つながりを閉じ、次の画面の入力欄に打っても入らなくなる
  final left = Completer<void>();
  var shown = false;
  void watch() {
    if (openCount.value > 0) {
      shown = true;
    } else if (shown && !left.isCompleted) {
      // 片付けは描画の途中なので、次の画面はそのフレームが終わってから開く
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!left.isCompleted) left.complete();
      });
    }
  }

  // 本人確認を開けずに終わったとき (権限が無く見つからない画面になったなど) も待ち続けない
  void watchRoute() {
    final matches = router.routerDelegate.currentConfiguration;
    if (!shown &&
        !left.isCompleted &&
        (matches.isError || !matches.uri.path.endsWith('/reauthenticate'))) {
      left.complete();
    }
  }

  final location = _reauthenticationLocation(
    router.routerDelegate.currentConfiguration,
  );
  if (location == null) return false;

  openCount.addListener(watch);
  router.routerDelegate.addListener(watchRoute);
  try {
    router.go(location, extra: openedInApp);
    await left.future;
  } finally {
    openCount.removeListener(watch);
    router.routerDelegate.removeListener(watchRoute);
  }
  // 開いた元の画面ごと片付いたときは、もう知らせる先が無い
  if (!context.mounted) return false;
  return container.read(reauthenticationProvider) != before;
}

/// 本人確認は、それを求める設定の画面の子のルートにしてあり、下にその画面が残る。
/// 設定の外 (設定から出たあとに、知らせの「もう一度」を押したなど) では、設定の画面の上に開く
String? _reauthenticationLocation(RouteMatchList matches) {
  final groupId = matches.pathParameters['groupId'];
  if (groupId == null) return null;
  final here = matches.uri.path;
  // もう開いている本人確認を開き直すと、go が何も変えず、閉じるのを待てない
  if (here.endsWith('/reauthenticate')) return null;
  final items = [
    SettingsTopPageRoute(groupId).location,
    SettingsPasswordPageRoute(groupId).location,
    SettingsEmailPageRoute(groupId).location,
  ];
  final parent = items.contains(here) ? here : items.first;
  return '$parent/reauthenticate';
}
