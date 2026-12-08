import 'package:flutter/foundation.dart';

/// ブラウザの戻る・進むで履歴を移ったことを知らせる
class HistoryTraversals extends ChangeNotifier {
  void traversed() => notifyListeners();
}

final historyTraversals = HistoryTraversals();
