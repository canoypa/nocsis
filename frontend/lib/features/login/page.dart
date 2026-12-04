import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/login_form.dart';
import 'package:nocsis/core/auth_failure.dart';
import 'package:nocsis/core/window_size_class.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  String? _googleError;
  String? _passwordError;

  void _showError({String? google, String? password}) {
    if (!mounted) return;
    setState(() {
      _googleError = google;
      _passwordError = password;
    });
  }

  Future<bool> _passwordLogin(String email, String password) async {
    try {
      await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
    } on FirebaseAuthException catch (e) {
      final message = passwordLoginFailureMessage(e.code);
      _showError(password: message ?? 'ログインできませんでした。');
      // 想定していない失敗は、エラーとして集める
      if (message == null) rethrow;
      return false;
    } catch (_) {
      _showError(password: 'ログインできませんでした。');
      rethrow;
    }
    return true;
  }

  Future<void> _googleLogin() async {
    try {
      await FirebaseAuth.instance.signInWithPopup(GoogleAuthProvider());
    } on FirebaseAuthException catch (e) {
      if (popupDismissedCodes.contains(e.code)) return;
      final message = googleLoginFailureMessage(e.code);
      _showError(google: message ?? 'ログインできませんでした。');
      // 想定していない失敗は、エラーとして集める
      if (message == null) rethrow;
    } catch (_) {
      _showError(google: 'ログインできませんでした。');
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) {
    final compact = context.windowSizeClass < .medium;

    return Scaffold(
      body: SafeArea(
        child: Align(
          alignment: compact ? Alignment.topCenter : Alignment.center,
          child: SingleChildScrollView(
            padding: compact
                ? const EdgeInsets.fromLTRB(16, 48, 16, 24)
                : const EdgeInsets.all(24),
            child: LoginForm(
              googleError: _googleError,
              passwordError: _passwordError,
              onGoogleLogin: _googleLogin,
              onPasswordLogin: _passwordLogin,
            ),
          ),
        ),
      ),
    );
  }
}

/// メールアドレスとパスワードでのログインの失敗に出す文。想定していない失敗は null
@visibleForTesting
String? passwordLoginFailureMessage(String code) => switch (code) {
  // アカウントがあるかを分からせないため、無いときとパスワードが違うときを同じ文にする
  _ when wrongCredentialCodes.contains(code) => 'メールアドレスまたはパスワードが正しくありません。',
  'too-many-requests' => _tooManyRequestsMessage,
  _ => null,
};

/// Google でのログインの失敗に出す文。想定していない失敗は null
@visibleForTesting
String? googleLoginFailureMessage(String code) => switch (code) {
  'too-many-requests' => _tooManyRequestsMessage,
  _ => null,
};

const _tooManyRequestsMessage = '試行回数が多すぎます。しばらくしてからもう一度お試しください。';
