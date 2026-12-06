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
  SystemNavigator.routeInformationUpdated(uri: opened.uri, state: opened.state);

  late final _HistoryDialogRoute route;
  void closeOnBrowserBack() {
    final value = provider.value;
    // go_router が自分で移るときの state は RouteInformationState で、ブラウザから届く履歴と分けられる。
    // ダイアログの上に開いた画面 (本人確認など) を戻るときは、上の画面だけが閉じる
    if (identical(value, opened) || value.state is RouteInformationState) {
      return;
    }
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
  provider.addListener(closeOnBrowserBack);
  try {
    await Navigator.of(context, rootNavigator: true).push(route);
  } finally {
    provider.removeListener(closeOnBrowserBack);
  }
}

class _HistoryDialogRoute extends DialogRoute<void> {
  _HistoryDialogRoute({required super.context, required super.builder});
}

/// ダイアログや、履歴に積んで開いた画面を閉じる。
/// pop で閉じると閉じた状態が新しい履歴として積まれ、ブラウザの戻るで開き直してしまうので、
/// 積んだ履歴を戻して閉じる
void closeDialog(BuildContext context) {
  final opened = switch (ModalRoute.of(context)) {
    _HistoryDialogRoute() => true,
    // URL で直接開いた画面は、戻る先がこのアプリの外かもしれない
    _ =>
      GoRouter.of(context).routerDelegate.currentConfiguration.matches.last
          is ImperativeRouteMatch,
  };
  if (opened && backInBrowserHistory()) return;
  Navigator.of(context).pop();
}
