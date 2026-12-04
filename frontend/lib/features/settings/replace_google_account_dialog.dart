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
import 'package:collection/collection.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:nocsis/features/settings/user_provider.dart';

/// 連携する Google アカウントを選んでもらう。
/// ポップアップは押した直後にしか開けないので、もう一度ログインしたあとは、押してもらうまで待つ
class ReplaceGoogleAccountDialog extends ConsumerStatefulWidget {
  /// 開いてすぐ、もう一度ログインを求める
  final bool reauthenticate;

  const ReplaceGoogleAccountDialog({super.key, this.reauthenticate = false});

  @override
  ConsumerState<ReplaceGoogleAccountDialog> createState() =>
      ReplaceGoogleAccountDialogState();
}

class ReplaceGoogleAccountDialogState
    extends ConsumerState<ReplaceGoogleAccountDialog>
    with ContinueAfterReauthentication {
  /// 端末の時計がずれていても、ログインし直したことで決める
  late bool _reauthenticating = widget.reauthenticate;

  @override
  void initState() {
    super.initState();
    if (_reauthenticating) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _reauthenticate();
      });
    }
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
      reauthenticate: true,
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
    final googleEmail = ref
        .watch(authenticatedUserProvider)
        .providerData
        .firstWhereOrNull((e) => e.providerId == GoogleAuthProvider.PROVIDER_ID)
        ?.email;

    return SettingsDialog(
      title: '別アカウントと連携する',
      content: SettingsDialogSupportingText(
        googleEmail == null
            ? '選択した Google アカウントでログインするように変更します。'
            : '選択した Google アカウントでログインするように変更します。現在の $googleEmail ではログインできなくなります。',
      ),
      actions: [
        const SettingsDialogCancelButton(),
        TextButton(onPressed: _pick, child: const Text('アカウントを選択')),
      ],
    );
  }
}
