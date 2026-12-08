import 'dart:js_interop';

import 'package:nocsis/core/history_traversals.dart';
import 'package:web/web.dart' as web;

bool backInBrowserHistory() {
  web.window.history.back();
  return true;
}

void listenBrowserHistoryTraversals() {
  web.window.addEventListener(
    'popstate',
    ((web.Event _) => historyTraversals.traversed()).toJS,
  );
}

const _dialogEntryKey = 'nocsis.dialogEntry';

void markDialogEntry(Uri uri) =>
    web.window.sessionStorage.setItem(_dialogEntryKey, uri.toString());

void clearDialogEntry() =>
    web.window.sessionStorage.removeItem(_dialogEntryKey);

void leaveStaleDialogEntry() {
  final marked = web.window.sessionStorage.getItem(_dialogEntryKey);
  if (marked == null) return;
  web.window.sessionStorage.removeItem(_dialogEntryKey);
  // URL を打って開き直したときは、今の履歴はダイアログの履歴ではない
  final navigations = web.window.performance
      .getEntriesByType('navigation')
      .toDart;
  if (navigations.isEmpty) return;
  final type = (navigations.first as web.PerformanceNavigationTiming).type;
  if (type != 'reload' && type != 'back_forward') return;
  final here = web.window.location.pathname + web.window.location.search;
  if (marked == here) web.window.history.back();
}
