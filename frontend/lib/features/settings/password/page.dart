import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nocsis/components/page_body.dart';
import 'package:nocsis/components/subpage_scaffold.dart';
import 'package:nocsis/features/settings/item_navigation.dart';
import 'package:nocsis/features/settings/reauthentication_redirect.dart';
import 'package:nocsis/features/settings/user_provider.dart';

/// パスワードを設定・変更する画面
class SettingsPasswordPage extends ConsumerStatefulWidget {
  const SettingsPasswordPage({super.key});

  @override
  ConsumerState<SettingsPasswordPage> createState() =>
      _SettingsPasswordPageState();
}

class _SettingsPasswordPageState extends ConsumerState<SettingsPasswordPage> {
  final _password = TextEditingController();
  bool _invisible = true;
  bool _submitting = false;
  String? _error;

  // TODO(#1905): パスワードのポリシーが決まったら、条件をそれに合わせる
  bool get _canSubmit => !_submitting && _password.text.length >= 6;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit(User user, {required bool hasPassword}) async {
    setState(() {
      _submitting = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);

    try {
      await user.updatePassword(_password.text);
    } on FirebaseAuthException catch (error) {
      final requiresRecentLogin = error.code == 'requires-recent-login';
      final weakPassword = error.code == 'weak-password';
      if (requiresRecentLogin && mounted) {
        // 入っている間にログインから時間がたった。入力はこの画面に残したまま確かめ、押し直してもらう
        await reauthenticate(context);
      }
      if (mounted) {
        setState(() {
          _submitting = false;
          if (weakPassword) {
            _error = 'パスワードが弱すぎます。';
          } else if (!requiresRecentLogin) {
            _error = _failed(hasPassword);
          }
        });
      }
      // 想定していない失敗は、エラーとして集める
      if (!requiresRecentLogin && !weakPassword) rethrow;
      return;
    } catch (_) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _error = _failed(hasPassword);
        });
      }
      rethrow;
    }

    // 変えている間に画面を出ていても、変えられたことは伝える
    messenger.showSnackBar(
      SnackBar(content: Text(hasPassword ? 'パスワードを変更しました。' : 'パスワードを設定しました。')),
    );
    if (mounted) leaveSettingsItem(context);
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authenticatedUserProvider);
    final hasPassword = user.providerData.any(
      (e) => e.providerId == 'password',
    );

    return SubpageScaffold(
      title: Text(hasPassword ? 'パスワードの変更' : 'パスワードの設定'),
      onBack: () => leaveSettingsItem(context),
      child: PageBody(
        // 設定すると Google のログインに替わるのでなく、ログインの手段が増える。
        // 変更すると、Firebase がほかの端末のリフレッシュトークンを失効させる
        description: hasPassword
            ? '変更すると、ほかの端末ではログインし直す必要があります。'
            : '設定すると、メールアドレスとパスワードでもログインできます。',
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 24,
            children: [
              TextField(
                controller: _password,
                autofocus: true,
                obscureText: _invisible,
                autofillHints: const [AutofillHints.newPassword],
                onChanged: (_) => setState(() => _error = null),
                onSubmitted: (_) {
                  if (_canSubmit) _submit(user, hasPassword: hasPassword);
                },
                decoration: InputDecoration(
                  labelText: '新しいパスワード',
                  helperText: '6 文字以上で入力してください',
                  errorText: _error,
                  suffixIcon: IconButton(
                    tooltip: _invisible ? 'パスワードを表示' : 'パスワードを隠す',
                    onPressed: () => setState(() => _invisible = !_invisible),
                    icon: Icon(
                      _invisible ? Symbols.visibility_off : Symbols.visibility,
                    ),
                  ),
                ),
              ),
              FilledButton(
                onPressed: _canSubmit
                    ? () => _submit(user, hasPassword: hasPassword)
                    : null,
                child: Text(hasPassword ? '変更' : '設定'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

String _failed(bool hasPassword) => hasPassword
    ? 'パスワードを変更できませんでした。しばらくしてからもう一度お試しください。'
    : 'パスワードを設定できませんでした。しばらくしてからもう一度お試しください。';
