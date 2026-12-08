import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/core/browser_history.dart';
import 'package:nocsis/core/history_traversals.dart';

/// ダイアログを開く。開くときにブラウザの履歴へ今と同じ URL と状態を1つ積み、
/// ブラウザの戻るでその履歴を戻ったら、下の画面は残したままダイアログだけを閉じる。
/// ダイアログをルートにしないのは、ルートは URL を持ち、その URL でダイアログを直接開けてしまうから
Future<void> showHistoryDialog(
  BuildContext context, {
  required WidgetBuilder builder,
}) async {
  final opened = GoRouter.of(context).routeInformationProvider.value;
  // state も同じものを積む。この履歴へ進んだときに、go で渡した extra や積んだ画面が消えないように
  SystemNavigator.routeInformationUpdated(uri: opened.uri, state: opened.state);
  markDialogEntry(opened.uri);

  late final _HistoryDialogRoute route;
  void closeOnBrowserBack() {
    // ダイアログを開いている間に履歴を移ったなら、ダイアログの履歴から離れている
    clearDialogEntry();
    // ダイアログの上には画面を積まないので、ダイアログが一番上のときに履歴を移ったなら、
    // ダイアログの履歴から下の画面の履歴へ戻ったもの
    if (route.isCurrent) route.navigator!.pop();
  }

  route = _HistoryDialogRoute(
    context: context,
    builder: (context) => PopScope(
      // バリアや Esc で閉じるときも、積んだ履歴を戻して閉じる
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) closeDialog(context);
      },
      child: builder(context),
    ),
  );
  listenBrowserHistoryTraversals();
  historyTraversals.addListener(closeOnBrowserBack);
  try {
    await Navigator.of(context, rootNavigator: true).push(route);
  } finally {
    historyTraversals.removeListener(closeOnBrowserBack);
    clearDialogEntry();
  }
}

class _HistoryDialogRoute extends DialogRoute<void> {
  _HistoryDialogRoute({required super.context, required super.builder});

  /// 履歴を戻して閉じ始めた。戻った知らせが届く前に閉じる操作が重なっても、2つ戻らないようにする
  bool closing = false;
}

/// ダイアログを閉じる。pop で閉じると閉じた状態が新しい履歴として積まれ、ブラウザの戻るで
/// 開き直してしまうので、積んだ履歴を戻して閉じる
void closeDialog(BuildContext context) {
  final route = ModalRoute.of(context);
  if (route is _HistoryDialogRoute) {
    if (route.closing) return;
    route.closing = true;
    // 戻った知らせが届く前に読み込み直されても、下の画面の履歴から更に戻らない
    clearDialogEntry();
    if (backInBrowserHistory()) return;
    route.navigator!.pop();
    return;
  }
  Navigator.of(context).pop();
}
