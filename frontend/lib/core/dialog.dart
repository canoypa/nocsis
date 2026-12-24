import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/core/browser_history.dart';

/// ダイアログの後ろを暗くする色。M3 の scrim の 32%。[DialogRoute] を直接使うと、色を渡さなければ 54% になる
Color dialogBarrierColor(BuildContext context) =>
    Theme.of(context).colorScheme.scrim.withValues(alpha: 0.32);

/// ダイアログを開く。開くときにブラウザの履歴へ今と同じ URL と状態を1つ積み、
/// ブラウザの戻るでその履歴を戻ったら、下の画面は残したままダイアログだけを閉じる。
/// 確認のように、それだけを URL で開くものでないダイアログに使う。フォームは URL を持つ DialogPage にする
///
/// 中身が自分で pop して閉じるダイアログ (DatePickerDialog など) も使える。pop で渡した値を返す
Future<T?> showHistoryDialog<T>(
  BuildContext context, {
  required WidgetBuilder builder,
}) => _showWithHistory(
  context,
  builder: builder,
  show: (builder) => Navigator.of(context, rootNavigator: true).push(
    DialogRoute<T>(
      context: context,
      barrierColor: dialogBarrierColor(context),
      builder: builder,
    ),
  ),
);

/// モーダルのボトムシートを開く。履歴と閉じ方は [showHistoryDialog] と同じで、ブラウザの戻るで
/// シートだけを閉じ、[closeDialog] で閉じる。[context] に一番近い Navigator に載せるので、同じ Navigator に
/// 後から載せた画面は、閉じていくシートの上に重なる
Future<void> showHistoryBottomSheet(
  BuildContext context, {
  required WidgetBuilder builder,
}) => _showWithHistory(
  context,
  builder: builder,
  show: (builder) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: builder,
  ),
);

/// 履歴を積んで開いたダイアログやシートの状態。開いた route に結びつける
class _History {
  /// 履歴を戻して閉じ始めた。戻った知らせが届く前に閉じる操作が重なっても、2つ戻らないようにする
  bool closing = false;

  /// 処理中の操作。成功したかを返す。結果が出るまでは閉じない
  Future<bool>? pending;
}

// showModalBottomSheet は作った route を返さないので、中身を作るときに受け取った route に結びつける
final _histories = Expando<_History>();

Future<T?> _showWithHistory<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  required Future<T?> Function(WidgetBuilder builder) show,
}) async {
  final provider = GoRouter.of(context).routeInformationProvider;
  final opened = provider.value;
  SystemNavigator.routeInformationUpdated(uri: opened.uri, state: opened.state);

  final history = _History();
  ModalRoute<Object?>? route;
  void closeOnBrowserBack() {
    final value = provider.value;
    // go_router が自分で移るときの state は RouteInformationState で、ブラウザから届く履歴と分けられる
    if (identical(value, opened) || value.state is RouteInformationState) {
      return;
    }
    final current = route;
    // ダイアログの上には画面を積まないので、ダイアログが一番上のときに届いた戻るは、
    // ダイアログの履歴から下の画面の履歴へ戻ったもの
    if (current == null || !current.isCurrent) return;
    // 履歴はもう戻っているので、ほかから閉じるときに重ねて戻らない
    history.closing = true;
    final pending = history.pending;
    if (pending == null) {
      current.navigator!.pop();
      return;
    }
    // 処理中なら結果を待ち、失敗したらダイアログに留まって、戻った履歴を積み直す
    pending.then((succeeded) {
      if (!current.isCurrent) return;
      if (succeeded) {
        current.navigator!.pop();
        return;
      }
      history.closing = false;
      SystemNavigator.routeInformationUpdated(
        uri: opened.uri,
        state: opened.state,
      );
    });
  }

  provider.addListener(closeOnBrowserBack);
  try {
    return await show((context) {
      if (ModalRoute.of(context) case final opening? when route == null) {
        route = opening;
        _histories[opening] = history;
      }
      return PopScope(
        // バリアや Esc で閉じるときも、積んだ履歴を戻して閉じる
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) closeDialog(context);
        },
        child: builder(context),
      );
    });
  } finally {
    provider.removeListener(closeOnBrowserBack);
    // 中身が自分で pop して閉じたときは、積んだ履歴が残る。残すと、ブラウザの戻るが1回空振りする。
    // アプリが別の画面へ移ってダイアログが消えたときは、移った先の履歴なので戻らない
    if (!history.closing && identical(provider.value, opened)) {
      backInBrowserHistory();
    }
  }
}

/// ダイアログでの操作 [operation] を行う。結果が出るまで、[closeDialog] やブラウザの戻るで閉じようとしても待たせる。
/// 失敗はダイアログが `BasicDialog` の `problem` で出す
Future<bool> runDialogOperation(
  BuildContext context,
  Future<bool> Function() operation,
) {
  final future = operation();
  final route = ModalRoute.of(context);
  final history = route == null ? null : _histories[route];
  if (history != null) {
    final pending = future.then((s) => s, onError: (_) => false);
    history.pending = pending;
    pending.whenComplete(() {
      if (identical(history.pending, pending)) history.pending = null;
    });
  }
  return future;
}

/// ダイアログを閉じる。showHistoryDialog で開いたものは、pop で閉じると閉じた状態が新しい履歴として積まれ、ブラウザの戻るで
/// 開き直してしまうので、積んだ履歴を戻して閉じる
void closeDialog(BuildContext context) {
  final route = ModalRoute.of(context);
  final history = route == null ? null : _histories[route];
  if (route != null && history != null) {
    if (history.closing) return;
    if (history.pending case final pending?) {
      // 処理中なら結果を待ち、失敗したらダイアログに留まる
      pending.then((succeeded) {
        if (succeeded && route.isCurrent && context.mounted) {
          closeDialog(context);
        }
      });
      return;
    }
    history.closing = true;
    if (backInBrowserHistory()) return;
    route.navigator!.pop();
    return;
  }
  // URL を持つダイアログは、PopScope で止めて URL の親へ戻る
  Navigator.of(context).maybePop();
}
