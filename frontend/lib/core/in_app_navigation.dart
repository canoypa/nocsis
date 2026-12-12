import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/core/browser_history.dart';

/// アプリの中から go で開いたことを、開いた画面に知らせる extra。
/// ブラウザの履歴にも残るので、進むで開き直したときも、1つ前の履歴は開いた元の画面になる
const openedInApp = 'opened-in-app';

final _leaving = Expando<bool>();

/// [leaveToParent] で離れ始めたか。履歴を戻った知らせが届くまでは、画面はまだ一番上に残る
bool isLeavingToParent(BuildContext context) {
  final route = ModalRoute.of(context);
  return route != null && (_leaving[route] ?? false);
}

/// [leaveToParent] で離れ始めたのをやめ、もう一度戻れるようにする。
/// 送っている途中の操作が失敗し、画面に留まったときに呼ぶ
void cancelLeavingToParent(BuildContext context) {
  final route = ModalRoute.of(context);
  if (route != null) _leaving[route] = false;
}

/// URL の親の画面へ戻る。アプリの中から開いたなら、開いたときに積んだ履歴を戻る。
/// pop で閉じると閉じた形が新しい履歴に積まれ、ブラウザの戻るで閉じた画面が開き直す。
/// URL を直接開いたなら、戻る先はこのアプリの外かもしれないので、親へ移る
void leaveToParent(BuildContext context, {required VoidCallback goParent}) {
  final route = ModalRoute.of(context);
  // 閉じる動きの間や、履歴を戻った知らせが届く前に続けて押されても、2つ戻らない
  if (route != null) {
    if (_leaving[route] ?? false) return;
    _leaving[route] = true;
  }
  if (GoRouterState.of(context).extra == openedInApp &&
      backInBrowserHistory()) {
    return;
  }
  final router = GoRouter.of(context);
  if (router.canPop()) {
    router.pop();
  } else {
    goParent();
  }
}
