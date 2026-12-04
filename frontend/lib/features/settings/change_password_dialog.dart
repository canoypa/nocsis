import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nocsis/features/settings/user_provider.dart';
import 'package:nocsis/features/settings/continue_after_reauthentication.dart';
import 'package:nocsis/features/settings/settings_dialog.dart';
import 'package:nocsis/routes/dialog_page.dart';

class ChangePasswordDialog extends ConsumerStatefulWidget {
  const ChangePasswordDialog({super.key});

  @override
  ChangePasswordDialogState createState() => ChangePasswordDialogState();
}

class ChangePasswordDialogState extends ConsumerState<ChangePasswordDialog>
    with ContinueAfterReauthentication {
  final TextEditingController passwordController = TextEditingController();

  bool _invisiblePassword = true;
  bool _setting = false;
  String? _fieldError;
  String? _error;

  @override
  void dispose() {
    passwordController.dispose();
    super.dispose();
  }

  bool get _canSet => !_setting && passwordController.text.isNotEmpty;

  Future<void> _set(User currentUser) async {
    setState(() {
      _setting = true;
      _fieldError = null;
      _error = null;
    });

    try {
      await currentUser.updatePassword(passwordController.text);
    } on FirebaseAuthException catch (error) {
      final requiresRecentLogin = error.code == 'requires-recent-login';
      final weakPassword = error.code == 'weak-password';
      if (mounted) {
        if (requiresRecentLogin) {
          reauthenticateThen(() => _set(currentUser));
        }
        setState(() {
          _setting = false;
          if (weakPassword) {
            _fieldError = 'パスワードが弱すぎます。';
          } else if (!requiresRecentLogin) {
            _error = _setFailed;
          }
        });
      }
      // 想定していない失敗は、エラーとして集める
      if (!requiresRecentLogin && !weakPassword) rethrow;
      return;
    } catch (_) {
      if (mounted) {
        setState(() {
          _setting = false;
          _error = _setFailed;
        });
      }
      rethrow;
    }

    if (!mounted) return;
    closeDialog(context);
  }

  @override
  Widget build(BuildContext context) {
    continueAfterReauthentication();
    final user = ref.watch(currentUserProvider);

    if (user == null) {
      return const SizedBox.shrink();
    }

    return SettingsDialog(
      title: 'パスワードを設定する',
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 24,
        children: [
          TextField(
            autofocus: true,
            controller: passwordController,
            autofillHints: const [AutofillHints.newPassword],
            obscureText: _invisiblePassword,
            onChanged: (_) => setState(() {
              _fieldError = null;
              _error = null;
            }),
            onSubmitted: (_) {
              if (_canSet) _set(user);
            },
            decoration: InputDecoration(
              labelText: '新しいパスワード',
              border: const OutlineInputBorder(),
              // TODO(#1905): パスワードのポリシーが決まったら、条件をそれに合わせる
              helperText: '6 文字以上で入力してください',
              errorText: _fieldError,
              suffixIcon: IconButton(
                tooltip: _invisiblePassword ? 'パスワードを表示' : 'パスワードを隠す',
                onPressed: () =>
                    setState(() => _invisiblePassword = !_invisiblePassword),
                icon: Icon(
                  _invisiblePassword
                      ? Symbols.visibility_off
                      : Symbols.visibility,
                ),
              ),
            ),
          ),
          if (_error case final error?) SettingsDialogError(error),
        ],
      ),
      actions: [
        const SettingsDialogCancelButton(),
        TextButton(
          onPressed: _canSet ? () => _set(user) : null,
          child: const Text('設定'),
        ),
      ],
    );
  }
}

const _setFailed = 'パスワードを設定できませんでした。しばらくしてからもう一度お試しください。';
