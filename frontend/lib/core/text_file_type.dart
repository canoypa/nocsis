/// 読み込んだテキストファイル
typedef TextFile = ({String name, String text});

/// 手元のテキストファイルを選ばせて返す。選ばずに閉じたら null
typedef PickTextFile = Future<TextFile?> Function({required String accept});

/// テキストファイルを手元に保存させる
typedef SaveTextFile = void Function(TextFile file);
