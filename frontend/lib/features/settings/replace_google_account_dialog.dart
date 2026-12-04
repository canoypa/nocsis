import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nocsis/features/settings/google_account_token_provider.dart';
import 'package:nocsis/routes/dialog_page.dart';
import 'package:nocsis/features/settings/replace_google_account.dart';
import 'package:nocsis/features/settings/continue_after_reauthentication.dart';
import 'package:nocsis/features/settings/settings_dialog.dart';
import 'package:collection/collection.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:nocsis/features/settings/user_provider.dart';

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

    final replacement = GoogleAccountReplacement.of(context);
    closeDialog(context);
    await replacement.submit(accessToken);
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
