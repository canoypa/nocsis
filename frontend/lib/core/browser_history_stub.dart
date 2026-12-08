/// ブラウザの履歴を1つ戻す。ブラウザでなければ何もせず false を返す
bool backInBrowserHistory() => false;

/// ブラウザの戻る・進むを [historyTraversals] に流し始める。二度目からは何もしない
void listenBrowserHistoryTraversals() {}

/// ダイアログの履歴にいることを、読み込み直しても残る所に書いておく
void markDialogEntry(Uri uri) {}

void clearDialogEntry() {}

/// ダイアログの履歴にいるまま読み込み直したら、その履歴を戻る。
/// ダイアログは読み込み直すと消えるので、残った履歴を戻っても何も変わらず、戻るが1回空振りする
void leaveStaleDialogEntry() {}
