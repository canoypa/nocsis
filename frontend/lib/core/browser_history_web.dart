import 'dart:js_interop';

import 'package:web/web.dart' as web;

bool backInBrowserHistory([int steps = 1]) {
  web.window.history.go(-steps);
  return true;
}

// History API には今いる履歴の位置を知る手段がない。Navigation API (Web 標準) の位置を読む。
// まだ対応していないブラウザでは null を返し、呼び出し側は位置を使わない判定に戻る
int? browserHistoryPosition() => _navigation?.currentEntry?.index;

@JS('navigation')
external _Navigation? get _navigation;

// package:web にまだ Navigation API が無いので、使う所だけ書く
extension type _Navigation._(JSObject _) implements JSObject {
  external _NavigationHistoryEntry? get currentEntry;
}

extension type _NavigationHistoryEntry._(JSObject _) implements JSObject {
  external int get index;
}
