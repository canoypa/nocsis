import 'package:collection/collection.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/login_form.dart';
import 'package:nocsis/core/window_size_class.dart';
import 'package:nocsis/features/settings/reauthentication_provider.dart';
import 'package:nocsis/features/settings/user_provider.dart';
import 'package:nocsis/routes/dialog_page.dart';

/// 変更が再認証を求めたときに開く。ログインし直せたら、開いた画面に戻る
class ReauthenticationPage extends ConsumerStatefulWidget {
  const ReauthenticationPage({super.key});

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

  /// ログインし直している間に戻られても、開いた画面には知らせる
  void _onReauthenticated(ReauthenticationNotifier reauthentication) {
    reauthentication.complete();
    if (mounted) closeDialog(context);
  }

  Future<void> _googleLogin(User user) async {
    final reauthentication = ref.read(reauthenticationProvider.notifier);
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
        'user-mismatch' => '現在ログインしている Google アカウントを選択してください。',
        'too-many-requests' => _tooManyRequests,
        _ => null,
      };
      _showError(google: message ?? 'ログインできませんでした。');
      // 想定していない失敗は、エラーとして集める
      if (message == null) rethrow;
      return;
    }
    _onReauthenticated(reauthentication);
  }

  Future<bool> _passwordLogin(User user, String email, String password) async {
    final reauthentication = ref.read(reauthenticationProvider.notifier);
    final credential = EmailAuthProvider.credential(
      email: email,
      password: password,
    );
    try {
      await user.reauthenticateWithCredential(credential);
    } on FirebaseAuthException catch (e) {
      final message = _wrongCredential.contains(e.code)
          ? 'パスワードが正しくありません。'
          : e.code == 'too-many-requests'
          ? _tooManyRequests
          : null;
      _showError(password: message ?? 'ログインできませんでした。');
      // 想定していない失敗は、エラーとして集める
      if (message == null) rethrow;
      return false;
    }
    _onReauthenticated(reauthentication);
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
              title: '本人確認',
              description: '続行するには、パスワードを入力するか Google でログインしてください。',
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

const _tooManyRequests = '試行回数が多すぎます。しばらくしてからもう一度お試しください。';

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
