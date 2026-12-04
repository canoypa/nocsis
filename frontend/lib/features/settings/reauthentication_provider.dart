import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 再認証のページでログインし直せたことを、そのページを開いた変更のダイアログに知らせる
final reauthenticationProvider =
    NotifierProvider<ReauthenticationNotifier, int>(
      ReauthenticationNotifier.new,
    );

/// 値は、ログインし直せた回数
class ReauthenticationNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void complete() => state++;
}
