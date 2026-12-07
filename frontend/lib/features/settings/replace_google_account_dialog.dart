import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nocsis/features/settings/google_account_token_provider.dart';
import 'package:nocsis/core/dialog.dart';
import 'package:nocsis/features/settings/replace_google_account.dart';
import 'package:nocsis/components/basic_dialog.dart';
import 'package:collection/collection.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:nocsis/features/settings/user_provider.dart';

/// 連携する Google アカウントを選んでもらう。開く前に本人確認を済ませておく。
/// ポップアップは押した直後にしか開けないので、押してもらうまで待つ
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

    final replacement = GoogleAccountReplacement.of(context);
    closeDialog(context);
    await replacement.submit(accessToken);
  }

  @override
  Widget build(BuildContext context) {
    final googleEmail = ref
        .watch(authenticatedUserProvider)
        .providerData
        .firstWhereOrNull((e) => e.providerId == GoogleAuthProvider.PROVIDER_ID)
        ?.email;

    return BasicDialog(
      title: '別アカウントと連携する',
      content: BasicDialogSupportingText(
        googleEmail == null
            ? '選択した Google アカウントでログインするように変更します。'
            : '選択した Google アカウントでログインするように変更します。現在の $googleEmail ではログインできなくなります。',
      ),
      actions: [
        const BasicDialogCancelButton(),
        TextButton(onPressed: _pick, child: const Text('アカウントを選択')),
      ],
    );
  }
}
