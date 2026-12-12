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

/// 連携の変更に失敗したときに、設定の画面の見出しの直下に出す文。
/// 差し替えは画面やダイアログが閉じたあとも続くので、画面から直接は出さない
final googleAccountSwapProblemProvider =
    NotifierProvider<GoogleAccountSwapProblemNotifier, String?>(
      GoogleAccountSwapProblemNotifier.new,
    );

class GoogleAccountSwapProblemNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void set(String? value) => state = value;
}
