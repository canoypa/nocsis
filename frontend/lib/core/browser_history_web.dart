import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

bool backInBrowserHistory([int steps = 1]) {
  web.window.history.go(-steps);
  return true;
}

// 履歴の位置を知る公開の API はない。Flutter のエンジンが履歴の state に書く通し番号を読む。
// 形が変わって読めなければ null を返し、呼び出し側は位置を使わない判定に戻る
int? browserHistoryPosition() {
  final state = web.window.history.state;
  if (state == null || !state.isA<JSObject>()) return null;
  final serialCount = (state as JSObject)['serialCount'];
  if (serialCount == null || !serialCount.isA<JSNumber>()) return null;
  return (serialCount as JSNumber).toDartInt;
}
