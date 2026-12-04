import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/features/settings/reauthentication_provider.dart';
import 'package:nocsis/routes/router.dart';

/// 再認証のページを開き、ログインし直せてこの画面に戻ってきたら、続きを実行する
mixin ContinueAfterReauthentication<T extends ConsumerStatefulWidget>
    on ConsumerState<T> {
  VoidCallback? _continuation;
  bool _reauthenticated = false;

  void reauthenticateThen(VoidCallback continuation) {
    _continuation = continuation;
    _reauthenticated = false;
    ReauthenticationPageRoute(
      GoRouterState.of(context).pathParameters['groupId']!,
    ).push(context);
  }

  /// build で呼ぶ
  void continueAfterReauthentication() {
    ref.listen(reauthenticationProvider, (_, _) {
      if (_continuation != null) setState(() => _reauthenticated = true);
    });
    // 再認証のページが閉じる前に続けると、続きで閉じたときに再認証のページのほうを閉じてしまう
    final continuation = _continuation;
    if (!_reauthenticated ||
        continuation == null ||
        ModalRoute.isCurrentOf(context) != true) {
      return;
    }
    _continuation = null;
    _reauthenticated = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) continuation();
    });
  }
}
