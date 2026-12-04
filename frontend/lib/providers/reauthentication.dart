import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 本人確認のページでログインし直せたことを、そのページを開いた画面に知らせる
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
