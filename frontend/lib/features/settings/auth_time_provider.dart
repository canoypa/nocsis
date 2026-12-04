import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nocsis/providers/firebase.dart';

/// backend が再認証を求めるまでの時間。backend より少し短くして、選んだあとに弾かれにくくする
const _recentLogin = Duration(minutes: 4);

/// 最後にログイン (再認証を含む) した時刻
final authTimeProvider = StreamProvider.autoDispose<DateTime?>(
  (ref) => ref
      .watch(firebaseAuthProvider)
      .idTokenChanges()
      .asyncMap((user) async => (await user?.getIdTokenResult())?.authTime),
);

bool loggedInRecently(DateTime? authTime) =>
    authTime != null && DateTime.now().difference(authTime) < _recentLogin;

/// 端末の時計で測る。ID トークンの authTime はサーバーの時刻なので、端末の時計がずれていると今と比べられない
bool reauthenticatedRecently(DateTime reauthenticatedAt) =>
    DateTime.now().difference(reauthenticatedAt) < _recentLogin;
