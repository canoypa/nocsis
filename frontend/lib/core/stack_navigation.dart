import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/core/browser_history.dart';

final _leaving = Expando<bool>();

/// 開いた元の上に積んで開いた画面にいる
bool isStacked(BuildContext context) => _isStacked(GoRouter.of(context));

bool _isStacked(GoRouter router) =>
    router.routerDelegate.currentConfiguration.last is ImperativeRouteMatch;

/// 積んで開いた画面の中で行き先を替える。`go` はスタックを URL の親子で組み直し、
/// 下に積んだ開いた元を消してしまうので、積んでいるときはいちばん上だけを替える。
/// 積んだ画面はブラウザの履歴に1つだけ置き、ブラウザの戻るでも開いた元へ戻れるようにする。
/// 画面の中で1段深く入るときは [addToHistory] で履歴を積み、ブラウザの戻るで1段上へ戻れるようにする
void goWithinStack(
  BuildContext context,
  String location, {
  bool addToHistory = false,
}) {
  final router = GoRouter.of(context);
  if (_isStacked(router)) {
    if (addToHistory) {
      router.replace(location);
    } else {
      Router.neglect(context, () => router.replace(location));
    }
  } else {
    router.go(location);
  }
}

/// 戻るボタンで画面を離れる。積んで開いたなら開いた元へ、そうでなければ [parent] へ。
/// 積んだ画面を pop で閉じると、閉じた状態が新しい履歴として積まれ、ブラウザの戻るで
/// 開き直してしまうので、ブラウザでは履歴を戻して閉じる
/// [addedToHistory] は、この画面の中で goWithinStack で積んだ履歴の数
void leaveScreen(
  BuildContext context,
  String parent, {
  int addedToHistory = 0,
}) {
  final router = GoRouter.of(context);
  if (_isStacked(router)) {
    // 履歴を戻った知らせが届く前に続けて押されても、開いた元を越えて戻らない
    final route = ModalRoute.of(context);
    if (route != null) {
      if (_leaving[route] ?? false) return;
      _leaving[route] = true;
    }
    if (backInBrowserHistory(addedToHistory + 1)) return;
  }
  if (router.canPop()) {
    router.pop();
  } else {
    router.go(parent);
  }
}
