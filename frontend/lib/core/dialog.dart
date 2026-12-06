import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/core/browser_history.dart';

/// ダイアログを開く。開くときにブラウザの履歴へ今と同じ URL と状態を1つ積み、
/// ブラウザの戻るでその履歴を戻ったら、下の画面は残したままダイアログだけを閉じる。
/// ダイアログをルートにしないのは、ルートは URL を持ち、その URL でダイアログを直接開けてしまうから
Future<void> showHistoryDialog(
  BuildContext context, {
  required WidgetBuilder builder,
}) async {
  final provider = GoRouter.of(context).routeInformationProvider;
  final opened = provider.value;
  // ダイアログの下の画面の履歴。ここまで戻ったらダイアログを閉じる
  final below = browserHistoryPosition();
  SystemNavigator.routeInformationUpdated(uri: opened.uri, state: opened.state);

  late final _HistoryDialogRoute route;
  void closeOnBrowserBack() {
    final value = provider.value;
    // go_router が自分で移るときの state は RouteInformationState で、ブラウザから届く履歴と分けられる。
    // ダイアログの上に開いた画面 (本人確認など) を戻るときは、上の画面だけが閉じる
    if (identical(value, opened) || value.state is RouteInformationState) {
      return;
    }
    // ダイアログの履歴と下の画面の履歴は URL も state も同じなので、位置でしか分けられない。
    // 位置が読めないときは、ダイアログが一番上のときに届いた戻るだけを、ダイアログを閉じる戻るとみなす
    final position = below == null ? null : browserHistoryPosition();
    final wentBelow = position == null ? route.isCurrent : position <= below!;
    if (!wentBelow || !route.isActive) return;
    if (route.isCurrent) {
      route.navigator!.pop();
    } else {
      // ダイアログの上に開いた画面ごと、2つ以上まとめて戻ったとき
      route.navigator!.removeRoute(route);
    }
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
  provider.addListener(closeOnBrowserBack);
  try {
    await Navigator.of(context, rootNavigator: true).push(route);
  } finally {
    provider.removeListener(closeOnBrowserBack);
  }
}

class _HistoryDialogRoute extends DialogRoute<void> {
  _HistoryDialogRoute({required super.context, required super.builder});

  /// 履歴を戻して閉じ始めた。戻った知らせが届く前に閉じる操作が重なっても、2つ戻らないようにする
  bool closing = false;
}

/// ダイアログや、履歴に積んで開いた画面を閉じる。
/// pop で閉じると閉じた状態が新しい履歴として積まれ、ブラウザの戻るで開き直してしまうので、
/// 積んだ履歴を戻して閉じる
void closeDialog(BuildContext context) {
  final route = ModalRoute.of(context);
  if (route is _HistoryDialogRoute) {
    if (route.closing) return;
    route.closing = true;
    if (backInBrowserHistory()) return;
    route.navigator!.pop();
    return;
  }
  // URL で直接開いた画面は、戻る先がこのアプリの外かもしれない
  final pushed =
      GoRouter.of(context).routerDelegate.currentConfiguration.matches.last
          is ImperativeRouteMatch;
  if (pushed && backInBrowserHistory()) return;
  Navigator.of(context).pop();
}
