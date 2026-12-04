import 'package:collection/collection.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/login_form.dart';
import 'package:nocsis/core/window_size_class.dart';
import 'package:nocsis/features/settings/reauthentication_provider.dart';
import 'package:nocsis/features/settings/user_provider.dart';
import 'package:nocsis/routes/dialog_page.dart';

/// 変更が再認証を求めたときに開く。ログインし直せたら、continueUri があればそこへ移り、なければ開いた画面に戻る
class ReauthenticationPage extends ConsumerStatefulWidget {
  final Uri? continueUri;

  const ReauthenticationPage({super.key, this.continueUri});

  @override
  ConsumerState<ReauthenticationPage> createState() =>
      _ReauthenticationPageState();
}

class _ReauthenticationPageState extends ConsumerState<ReauthenticationPage> {
  String? _googleError;
  String? _passwordError;

  void _showError({String? google, String? password}) {
    if (!mounted) return;
    setState(() {
      _googleError = google;
      _passwordError = password;
    });
  }

  void _onReauthenticated() {
    ref.read(reauthenticationProvider.notifier).complete();
    if (!mounted) return;
    final continueUri = widget.continueUri;
    if (continueUri == null) {
      closeDialog(context);
      return;
    }
    // 戻ったときに、もう一度この画面を開かないよう置き換える
    GoRouter.of(context).replace(continueUri.toString());
  }

  Future<void> _googleLogin(User user) async {
    final googleEmail = user.providerData
        .firstWhereOrNull((e) => e.providerId == GoogleAuthProvider.PROVIDER_ID)
        ?.email;
    final provider = GoogleAuthProvider();
    if (googleEmail != null) {
      provider.setCustomParameters({'login_hint': googleEmail});
    }
    try {
      await user.reauthenticateWithPopup(provider);
    } on FirebaseAuthException catch (e) {
      if (_popupDismissed.contains(e.code)) return;
      final message = switch (e.code) {
        'user-mismatch' => '今ログインしている Google アカウントを選んでください。',
        'too-many-requests' => _tooManyRequests,
        _ => null,
      };
      _showError(google: message ?? 'ログインできませんでした。');
      // 想定していない失敗は、エラーとして集める
      if (message == null) rethrow;
      return;
    }
    _onReauthenticated();
  }

  Future<bool> _passwordLogin(User user, String email, String password) async {
    final credential = EmailAuthProvider.credential(
      email: email,
      password: password,
    );
    try {
      await user.reauthenticateWithCredential(credential);
    } on FirebaseAuthException catch (e) {
      final message = _wrongCredential.contains(e.code)
          ? 'パスワードが違います。'
          : e.code == 'too-many-requests'
          ? _tooManyRequests
          : null;
      _showError(password: message ?? 'ログインできませんでした。');
      // 想定していない失敗は、エラーとして集める
      if (message == null) rethrow;
      return false;
    }
    _onReauthenticated();
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authenticatedUserProvider);
    final compact = context.windowSizeClass < .medium;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: '戻る',
          onPressed: () => closeDialog(context),
          icon: const Icon(Symbols.arrow_back),
        ),
      ),
      body: SafeArea(
        top: false,
        child: Align(
          alignment: compact ? Alignment.topCenter : Alignment.center,
          child: SingleChildScrollView(
            padding: compact
                ? const EdgeInsets.fromLTRB(16, 0, 16, 24)
                : const EdgeInsets.all(24),
            child: LoginForm(
              title: 'もう一度ログイン',
              description: 'この変更には、もう一度ログインが必要です。',
              email: user.email,
              googleError: _googleError,
              passwordError: _passwordError,
              onGoogleLogin: () => _googleLogin(user),
              onPasswordLogin: (email, password) =>
                  _passwordLogin(user, email, password),
            ),
          ),
        ),
      ),
    );
  }
}

const _tooManyRequests = 'ログインを試した回数が多すぎるため、しばらくログインできません。';

/// 利用者がポップアップを閉じたときの失敗
const _popupDismissed = ['popup-closed-by-user', 'cancelled-popup-request'];

/// 入力したパスワードが、今ログインしているアカウントと合わないときの失敗
const _wrongCredential = [
  'invalid-credential',
  'wrong-password',
  'user-mismatch',
  'user-not-found',
  'invalid-email',
];
