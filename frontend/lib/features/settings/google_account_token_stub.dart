Future<void> loadGoogleAccountPicker() async {}

/// Web 以外には Google のアカウント選択がないので、選ばずに閉じたことにする
Future<String?> pickGoogleAccountToken() async => null;
