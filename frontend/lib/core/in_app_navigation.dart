import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/core/browser_history.dart';
import 'package:nocsis/providers/pending_operations.dart';

/// アプリの中から go で開いたことを、開いた画面に知らせる extra。
/// ブラウザの履歴にも残るので、進むで開き直したときも、1つ前の履歴は開いた元の画面になる
const openedInApp = 'opened-in-app';

final _leaving = Expando<bool>();

/// [leaveToParent] で離れ始めたか。履歴を戻った知らせが届くまでは、画面はまだ一番上に残る
bool isLeavingToParent(BuildContext context) {
  final route = ModalRoute.of(context);
  return route != null && (_leaving[route] ?? false);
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
  final operations = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(pendingOperationsProvider);
  if (operations.busy) {
    // 履歴を戻ってから留まると、ブラウザの履歴と画面が食い違う。結果を待ってから戻る
    operations.settle().then((succeeded) {
      if (!context.mounted) return;
      if (route != null) _leaving[route] = false;
      if (succeeded) leaveToParent(context, goParent: goParent);
    });
    return;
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
