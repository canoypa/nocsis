import 'package:firebase_auth/firebase_auth.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nocsis/features/settings/google_account_token_provider.dart';
import 'package:nocsis/features/settings/user_provider.dart';
import 'package:nocsis/routes/dialog_page.dart';
import 'package:nocsis/features/settings/auth_time_provider.dart';
import 'package:nocsis/features/settings/google_account_swap_provider.dart';
import 'package:nocsis/features/settings/replace_google_account.dart';
import 'package:nocsis/features/settings/reauthentication_dialog.dart';
import 'package:nocsis/features/settings/dialog_form.dart';

/// 再認証してから、連携する Google アカウントを選んでもらう
class ReplaceGoogleAccountDialog extends ConsumerStatefulWidget {
  const ReplaceGoogleAccountDialog({super.key});

  @override
  ConsumerState<ReplaceGoogleAccountDialog> createState() =>
      ReplaceGoogleAccountDialogState();
}

class ReplaceGoogleAccountDialogState
    extends ConsumerState<ReplaceGoogleAccountDialog> {
  bool reauthenticating = true;

  /// 端末の時計を直されても狂わないように、時刻でなく経過で測る
  Stopwatch? _sinceReauthentication;

  Future<void> _onReauthenticated(User user) async {
    _sinceReauthentication = Stopwatch()..start();
    await user.getIdToken(true);
    if (!mounted) return;
    setState(() => reauthenticating = false);
  }

  /// 閉じてから、選んだアカウントに差し替える
  Future<void> _pick() async {
    final sinceReauthentication = _sinceReauthentication;
    if (sinceReauthentication == null ||
        !reauthenticatedRecently(sinceReauthentication.elapsed)) {
      setState(() => reauthenticating = true);
      return;
    }
    final accessToken = await ref.read(pickGoogleAccountTokenProvider)();
    if (accessToken == null || !mounted) return;

    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final location = GoRouterState.of(context).uri.toString();
    closeDialog(context);

    try {
      final result = await submitGoogleAccount(
        container,
        messenger,
        accessToken,
      );
      if (result == ReplaceGoogleAccountResult.requiresRecentLogin) {
        router.push(location);
      }
    } finally {
      container
          .read(googleAccountSwapStateProvider.notifier)
          .set(GoogleAccountSwapState.idle);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authenticatedUserProvider);

    return ReauthenticationDialog(
      title: '別アカウントと連携する',
      currentUser: user,
      reauthenticating: reauthenticating,
      onReauthenticated: () => _onReauthenticated(user),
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
