import 'dart:js_interop';

import 'package:nocsis/core/history_traversals.dart';
import 'package:web/web.dart' as web;

bool backInBrowserHistory() {
  web.window.history.back();
  return true;
}

var _listening = false;

void listenBrowserHistoryTraversals() {
  if (_listening) return;
  _listening = true;
  web.window.addEventListener(
    'popstate',
    ((web.Event _) => historyTraversals.traversed()).toJS,
  );
}
