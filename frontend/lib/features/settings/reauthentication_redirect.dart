import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/core/dialog.dart';
import 'package:nocsis/providers/reauthentication.dart';
import 'package:nocsis/routes/router.dart';

/// 本人確認から戻って開き直したダイアログに渡すもの
class ReauthenticationResume {
  /// 本人確認を求めたときに入力していた値
  final String input;

  /// 確かめられて戻った。false なら、確かめずに戻った
  final bool reauthenticated;

  const ReauthenticationResume({
    required this.input,
    required this.reauthenticated,
  });
}

/// 本人確認が要るかもしれないダイアログを開く。ダイアログが本人確認を求めたら、閉じて本人確認の
/// 画面へ移り、戻ってきたら同じダイアログを開き直す。確かめずに戻ったときも、入力していた値のまま
/// ダイアログに戻す。[reauthenticateFirst] なら、開く前に本人確認の画面へ移り、確かめずに戻ったら開かない。
/// 本人確認の画面をダイアログの上に積まないのは、積むとブラウザの戻る・進むで、ダイアログの履歴と
/// その下の画面の履歴 (URL も state も同じ) を見分けられないから
Future<void> showReauthenticatingDialog(
  BuildContext context, {
  required Widget Function(ReauthenticationResume? resume) builder,
  bool reauthenticateFirst = false,
}) async {
  if (reauthenticateFirst && !await _reauthenticate(context)) return;
  ReauthenticationResume? resume;
  while (true) {
    if (!context.mounted) return;
    final request = _ReauthenticationRequest();
    final opened = resume;
    await showHistoryDialog(
      context,
      builder: (_) =>
          _ReauthenticationScope(request: request, child: builder(opened)),
    );
    final input = request.input;
    if (input == null || !context.mounted) return;
    resume = ReauthenticationResume(
      input: input,
      reauthenticated: await _reauthenticate(context),
    );
  }
}

/// 本人確認の画面へ移り、戻ってきたら、確かめられたかを返す
Future<bool> _reauthenticate(BuildContext context) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final delegate = GoRouter.of(context).routerDelegate;
  final before = container.read(reauthenticationProvider);

  // push の Future は、ブラウザの戻るなど履歴を戻って閉じたときには終わらないので、画面が消えるのを見る
  final left = Completer<void>();
  var shown = false;
  void watch() {
    final onReauthentication =
        delegate.currentConfiguration.last.matchedLocation ==
        ReauthenticationPageRoute.path;
    if (onReauthentication) {
      shown = true;
    } else if (shown && !left.isCompleted) {
      // Navigator がまだ本人確認の画面を持っているうちに開くと、ダイアログがその画面に付き、一緒に消える
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!left.isCompleted) left.complete();
      });
    }
  }

  delegate.addListener(watch);
  try {
    unawaited(const ReauthenticationPageRoute().push<void>(context));
    await left.future;
  } finally {
    delegate.removeListener(watch);
  }
  return container.read(reauthenticationProvider) != before;
}

/// showReauthenticatingDialog で開いたダイアログから、本人確認を求めてダイアログを閉じる。
/// [input] は、開き直したダイアログに渡す入力していた値
void requestReauthentication(BuildContext context, String input) {
  context
          .getInheritedWidgetOfExactType<_ReauthenticationScope>()!
          .request
          .input =
      input;
  closeDialog(context);
}

class _ReauthenticationRequest {
  String? input;
}

class _ReauthenticationScope extends InheritedWidget {
  final _ReauthenticationRequest request;

  const _ReauthenticationScope({required this.request, required super.child});

  @override
  bool updateShouldNotify(_ReauthenticationScope oldWidget) => false;
}
