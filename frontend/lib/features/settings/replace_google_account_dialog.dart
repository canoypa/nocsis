import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nocsis/features/settings/google_account_token_provider.dart';
import 'package:nocsis/routes/dialog_page.dart';
import 'package:nocsis/routes/router.dart';
import 'package:nocsis/features/settings/google_account_swap_provider.dart';
import 'package:nocsis/features/settings/replace_google_account.dart';
import 'package:nocsis/features/settings/settings_dialog.dart';
import 'package:nocsis/features/settings/dialog_form.dart';

/// 再認証のあとに開き、連携する Google アカウントを選んでもらう。
/// ポップアップは押した直後にしか開けないので、再認証から自動では続けない
class ReplaceGoogleAccountDialog extends ConsumerStatefulWidget {
  const ReplaceGoogleAccountDialog({super.key});

  @override
  ConsumerState<ReplaceGoogleAccountDialog> createState() =>
      ReplaceGoogleAccountDialogState();
}

class ReplaceGoogleAccountDialogState
    extends ConsumerState<ReplaceGoogleAccountDialog> {
  /// 閉じてから、選んだアカウントに差し替える
  Future<void> _pick() async {
    final accessToken = await ref.read(pickGoogleAccountTokenProvider)();
    if (accessToken == null || !mounted) return;

    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final state = GoRouterState.of(context);
    final reauthentication = ReauthenticationPageRoute(
      state.pathParameters['groupId']!,
      continueUri: state.uri,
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
