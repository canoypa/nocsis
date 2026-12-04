import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nocsis/features/settings/user_provider.dart';
import 'package:nocsis/features/settings/reauthentication_dialog.dart';
import 'package:nocsis/features/settings/dialog_form.dart';

class ChangeEmailDialog extends ConsumerStatefulWidget {
  final VoidCallback onSubmit;

  const ChangeEmailDialog({super.key, required this.onSubmit});

  @override
  ChangeEmailDialogState createState() => ChangeEmailDialogState();
}

class ChangeEmailDialogState extends ConsumerState<ChangeEmailDialog> {
  bool reauthenticating = false;
  String? _error;

  final TextEditingController emailController = TextEditingController();

  @override
  void dispose() {
    emailController.dispose();
    super.dispose();
  }

  Future<void> _changeEmail(User currentUser) async {
    if (emailController.text.isEmpty) {
      setState(() {
        reauthenticating = false;
        _error = 'メールアドレスを入力してください。';
      });
      return;
    }

    final messenger = ScaffoldMessenger.of(context);
    try {
      await currentUser.verifyBeforeUpdateEmail(emailController.text);
    } on FirebaseAuthException catch (error) {
      // 使われているアドレスでも送れたときと同じに見せ、ほかのアカウントがあるかを漏らさない
      if (error.code != 'email-already-in-use') {
        final requiresRecentLogin = error.code == 'requires-recent-login';
        final invalidEmail = error.code == 'invalid-email';
        if (mounted) {
          setState(() {
            reauthenticating = requiresRecentLogin;
            _error = requiresRecentLogin
                ? null
                : invalidEmail
                ? 'メールアドレスの形式が正しくありません。'
                : 'メールアドレスを変更できませんでした。';
          });
        }
        // 想定していない失敗は、エラーとして集める
        if (!requiresRecentLogin && !invalidEmail) rethrow;
        return;
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          reauthenticating = false;
          _error = 'メールアドレスを変更できませんでした。';
        });
      }
      rethrow;
    }

    if (!mounted) return;
    messenger.showSnackBar(const SnackBar(content: Text('確認のメールを送りました。')));
    widget.onSubmit();
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);

    if (user == null) {
      return const SizedBox.shrink();
    }

    return ReauthenticationDialog(
      title: 'メールアドレスを変更する',
      currentUser: user,
      reauthenticating: reauthenticating,
      onReauthenticated: () => _changeEmail(user),
      form: _changeEmailForm(user),
    );
  }

  Widget _changeEmailForm(User currentUser) {
    return DialogForm(
      title: 'メールアドレスを変更する',
      children: [
        const Text(
          '1. 新しいメールアドレスを入力して、「確認する」を押してください。\n2. 入力したメールアドレス宛に確認のメールが届きます。メールに含まれるリンクを開いて、メールアドレスの変更を完了してください。',
        ),
        const SizedBox(height: 8),
        const Text('※ 連携している Google アカウントは変更されません。'),
        SizedBox(height: isCompactDialog(context) ? 24 : 48),
        TextField(
          autofocus: true,
          controller: emailController,
          decoration: InputDecoration(
            labelText: '新しいメールアドレス',
            hintText: 'yourname@gmail.com',
            border: const OutlineInputBorder(),
            errorText: _error,
          ),
        ),
        const SizedBox(height: 24),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: () => _changeEmail(currentUser),
            child: const Text('確認する'),
          ),
        ),
      ],
    );
  }
}
