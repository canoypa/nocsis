import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nocsis/features/settings/google_account_token_provider.dart';
import 'package:nocsis/routes/dialog_page.dart';
import 'package:nocsis/routes/router.dart';
import 'package:nocsis/features/settings/google_account_swap_provider.dart';
import 'package:nocsis/features/settings/replace_google_account.dart';
import 'package:nocsis/features/settings/continue_after_reauthentication.dart';
import 'package:nocsis/features/settings/settings_dialog.dart';
import 'package:nocsis/features/settings/dialog_form.dart';

/// もう一度ログインしてもらってから、連携する Google アカウントを選んでもらう。
/// ポップアップは押した直後にしか開けないので、もう一度ログインしたあとは、押してもらうまで待つ
class ReplaceGoogleAccountDialog extends ConsumerStatefulWidget {
  const ReplaceGoogleAccountDialog({super.key});

  @override
  ConsumerState<ReplaceGoogleAccountDialog> createState() =>
      ReplaceGoogleAccountDialogState();
}

class ReplaceGoogleAccountDialogState
    extends ConsumerState<ReplaceGoogleAccountDialog>
    with ContinueAfterReauthentication {
  /// 開くのは、設定の画面で連携を変えるのにログインし直しが要ったときなので、いつも先に求める。
  /// ログインからの時間で省くと、端末の時計がずれているときに、backend が拒むのに省き続ける
  bool _reauthenticating = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _reauthenticate();
    });
  }

  void _reauthenticate() {
    reauthenticateThen(() => setState(() => _reauthenticating = false));
  }

  /// 閉じてから、選んだアカウントに差し替える
  Future<void> _pick() async {
    if (_reauthenticating) {
      _reauthenticate();
      return;
    }
    final accessToken = await ref.read(pickGoogleAccountTokenProvider)();
    if (accessToken == null || !mounted) return;

    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final reauthentication = ReplaceGoogleAccountDialogRoute(
      GoRouterState.of(context).pathParameters['groupId']!,
    );
    closeDialog(context);

    try {
      final result = await submitGoogleAccount(
        container,
        messenger,
        accessToken,
      );
      if (result == ReplaceGoogleAccountResult.requiresRecentLogin) {
        router.push(reauthentication.location);
      }
    } finally {
      container
          .read(googleAccountSwapStateProvider.notifier)
          .set(GoogleAccountSwapState.idle);
    }
  }

  @override
  Widget build(BuildContext context) {
    continueAfterReauthentication();
    return SettingsDialog(
      form: DialogForm(
        title: '別アカウントと連携する',
        children: [
          const Text('連携する Google アカウントを選んでください。'),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _pick,
              child: const Text('アカウントを選ぶ'),
            ),
          ),
        ],
      ),
    );
  }
}
