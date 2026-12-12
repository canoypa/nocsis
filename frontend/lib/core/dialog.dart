import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/core/browser_history.dart';
import 'package:nocsis/core/history_traversals.dart';

/// ダイアログを開く。開くときにブラウザの履歴へ今と同じ URL と状態を1つ積み、
/// ブラウザの戻るでその履歴を戻ったら、下の画面は残したままダイアログだけを閉じる。
/// 確認のように、それだけを URL で開くものでないダイアログに使う。フォームは URL を持つ DialogPage にする
Future<void> showHistoryDialog(
  BuildContext context, {
  required WidgetBuilder builder,
}) async {
  final opened = GoRouter.of(context).routeInformationProvider.value;
  SystemNavigator.routeInformationUpdated(uri: opened.uri, state: opened.state);

  late final _HistoryDialogRoute route;
  void closeOnBrowserBack() {
    // 閉じずに Navigator ごと片付いたときは push が終わらず、finally で外せない
    if (!route.isActive) {
      historyTraversals.removeListener(closeOnBrowserBack);
      return;
    }
    // ダイアログの上には画面を積まないので、ダイアログが一番上のときに履歴を移ったなら、
    // ダイアログの履歴から下の画面の履歴へ戻ったもの
    if (!route.isCurrent) return;
    // 履歴はもう戻っているので、ほかから閉じるときに重ねて戻らない
    route.closing = true;
    final pending = route.pending;
    if (pending == null) {
      route.navigator!.pop();
      return;
    }
    // 処理中なら結果を待ち、失敗したらダイアログに留まって、戻った履歴を積み直す
    pending.then((succeeded) {
      if (!route.isCurrent) return;
      if (succeeded) {
        route.navigator!.pop();
        return;
      }
      route.closing = false;
      SystemNavigator.routeInformationUpdated(
        uri: opened.uri,
        state: opened.state,
      );
    });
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
  }
}

class _HistoryDialogRoute extends DialogRoute<void> {
  _HistoryDialogRoute({required super.context, required super.builder});

  /// 履歴を戻して閉じ始めた。戻った知らせが届く前に閉じる操作が重なっても、2つ戻らないようにする
  bool closing = false;

  /// 処理中の操作。成功したかを返す。結果が出るまでは閉じない
  Future<bool>? pending;
}

/// ダイアログでの操作 [operation] を行う。結果が出るまで、[closeDialog] やブラウザの戻るで閉じようとしても待たせる。
/// 失敗はダイアログが `BasicDialog` の `problem` で出す
Future<bool> runDialogOperation(
  BuildContext context,
  Future<bool> Function() operation,
) {
  final future = operation();
  final route = ModalRoute.of(context);
  if (route is _HistoryDialogRoute) {
    final pending = future.then((s) => s, onError: (_) => false);
    route.pending = pending;
    pending.whenComplete(() {
      if (identical(route.pending, pending)) route.pending = null;
    });
  }
  return future;
}

/// ダイアログを閉じる。showHistoryDialog で開いたものは、pop で閉じると閉じた状態が新しい履歴として積まれ、ブラウザの戻るで
/// 開き直してしまうので、積んだ履歴を戻して閉じる
void closeDialog(BuildContext context) {
  final route = ModalRoute.of(context);
  if (route is _HistoryDialogRoute) {
    if (route.closing) return;
    if (route.pending case final pending?) {
      // 処理中なら結果を待ち、失敗したらダイアログに留まる
      pending.then((succeeded) {
        if (succeeded && route.isCurrent && context.mounted) {
          closeDialog(context);
        }
      });
      return;
    }
    route.closing = true;
    if (backInBrowserHistory()) return;
    route.navigator!.pop();
    return;
  }
  // URL を持つダイアログは、PopScope で止めて URL の親へ戻る
  Navigator.of(context).maybePop();
}
