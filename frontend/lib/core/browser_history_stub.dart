/// ブラウザの履歴を [steps] 戻す。ブラウザでなければ何もせず false を返す
bool backInBrowserHistory([int steps = 1]) => false;

/// 今いる履歴が、このタブの履歴の何番目か。ブラウザでなければ null
int? browserHistoryPosition() => null;
