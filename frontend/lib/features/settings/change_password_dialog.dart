import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nocsis/features/settings/user_provider.dart';
import 'package:nocsis/features/settings/reauthentication_dialog.dart';
import 'package:nocsis/features/settings/dialog_form.dart';

class ChangePasswordDialog extends ConsumerStatefulWidget {
  final VoidCallback onSubmit;

  const ChangePasswordDialog({super.key, required this.onSubmit});

  @override
  ChangePasswordDialogState createState() => ChangePasswordDialogState();
}

class ChangePasswordDialogState extends ConsumerState<ChangePasswordDialog> {
  bool reauthenticating = false;

  final TextEditingController passwordController = TextEditingController();
  bool invisiblePassword = true;
  bool hasError = false;
  String errorMessage = '';

  @override
  void dispose() {
    passwordController.dispose();
    super.dispose();
  }

  void _changePasswordVisibilityCallback() {
    setState(() {
      invisiblePassword = invisiblePassword ? false : true;
    });
  }

  IconData _passwordVisibilityIcon() {
    return invisiblePassword ? Symbols.visibility_off : Symbols.visibility;
  }

  Future<void> _changePassword(User currentUser) async {
    if (passwordController.text.isEmpty) {
      setState(() {
        reauthenticating = false;
        hasError = true;
        errorMessage = 'パスワードを入力してください。';
      });
      return;
    }

    try {
      await currentUser.updatePassword(passwordController.text);
    } on FirebaseAuthException catch (error) {
      if (!mounted) rethrow;
      switch (error.code) {
        case 'requires-recent-login':
          setState(() {
            reauthenticating = true;
          });
        case 'weak-password':
          setState(() {
            reauthenticating = false;
            hasError = true;
            errorMessage = 'パスワードが弱すぎます。';
          });
        default:
          setState(() {
            reauthenticating = false;
            hasError = true;
            errorMessage = 'パスワードを設定できませんでした。';
          });
          rethrow;
      }
      return;
    } catch (_) {
      if (mounted) {
        setState(() {
          reauthenticating = false;
          hasError = true;
          errorMessage = 'パスワードを設定できませんでした。';
        });
      }
      rethrow;
    }

    if (!mounted) return;
    setState(() {
      hasError = false;
    });

    widget.onSubmit();
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);

    if (user == null) {
      return const SizedBox.shrink();
    }

    return ReauthenticationDialog(
      title: 'パスワードを設定する',
      currentUser: user,
      reauthenticating: reauthenticating,
      onReauthenticated: () => _changePassword(user),
      form: _changePasswordForm(user),
    );
  }

  Widget _changePasswordForm(User currentUser) {
    return DialogForm(
      title: 'パスワードを設定する',
      children: [
        TextField(
          autofocus: true,
          controller: passwordController,
          autofillHints: const [AutofillHints.newPassword],
          decoration: InputDecoration(
            labelText: '新しいパスワード',
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              onPressed: _changePasswordVisibilityCallback,
              icon: Icon(_passwordVisibilityIcon()),
            ),
            errorText: hasError ? errorMessage : null,
          ),
          obscureText: invisiblePassword,
        ),
        const SizedBox(height: 24),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: () => _changePassword(currentUser),
            child: const Text('設定する'),
          ),
        ),
      ],
    );
  }
}
