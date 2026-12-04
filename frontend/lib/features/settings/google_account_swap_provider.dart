import 'package:flutter_riverpod/flutter_riverpod.dart';

enum GoogleAccountSwapState {
  idle,

  /// 再ログインかアカウントの選択の途中
  choosing,

  /// 選んだアカウントへの差し替えを待っている
  replacing,
}

final googleAccountSwapStateProvider =
    NotifierProvider<GoogleAccountSwapStateNotifier, GoogleAccountSwapState>(
      GoogleAccountSwapStateNotifier.new,
    );

class GoogleAccountSwapStateNotifier extends Notifier<GoogleAccountSwapState> {
  @override
  GoogleAccountSwapState build() => GoogleAccountSwapState.idle;

  void set(GoogleAccountSwapState value) => state = value;
}
