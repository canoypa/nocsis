import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:nocsis/core/dialog.dart';
import 'package:nocsis/core/in_app_navigation.dart';
import 'package:nocsis/core/pending_operations_exit.dart';

/// URL を持つダイアログのページ。下には URL の親の画面が残る。
/// キャンセル、バリア、Esc、保存の後のどれで閉じても、画面の ← と同じく URL の親へ戻る。
/// pop で閉じると閉じた形が新しい履歴に積まれ、ブラウザの戻るで開き直すので、PopScope で止めて戻る
class DialogPage<T> extends Page<T> {
  final Widget child;
  final void Function(BuildContext context) goParent;

  const DialogPage({super.key, required this.goParent, required this.child});

  @override
  Route<T> createRoute(BuildContext context) {
    return DialogRoute<T>(
      context: context,
      settings: this,
      barrierColor: dialogBarrierColor(context),
      builder: (context) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop) return;
          // 送っている途中なら結果を待ち、失敗していたら、失敗を見せるために留まる
          if (!await settleBeforeExit(context) || !context.mounted) return;
          leaveToParent(context, goParent: () => goParent(context));
        },
        child: _TakeBackFocus(child: child),
      ),
    );
  }
}

/// URL を直接開くと、下の画面もダイアログと同じ最初のフレームで作られる。
/// 下の画面の中の Navigator (シェルの本文) は、ページを加えたあとでフォーカスを自分の側へ移す (Route.didAdd) ので、
/// そのあとでダイアログへ戻す。戻さないと、欄に入力できず Esc でも閉じない
class _TakeBackFocus extends StatefulWidget {
  final Widget child;

  const _TakeBackFocus({required this.child});

  @override
  State<_TakeBackFocus> createState() => _TakeBackFocusState();
}

class _TakeBackFocusState extends State<_TakeBackFocus> {
  @override
  void initState() {
    super.initState();
    // Route.didAdd はフォーカスを microtask で移す。そのフレームの後の microtask で、それより後に戻す
    WidgetsBinding.instance.addPostFrameCallback((_) {
      scheduleMicrotask(() {
        if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
        FocusScope.of(context).requestFocus();
      });
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
