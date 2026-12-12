import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/login_form.dart';
import 'package:nocsis/components/problem_notice.dart';
import 'package:nocsis/core/auth_failure.dart';
import 'package:nocsis/core/window_size_class.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  String? _problem;

  void _showProblem(String? problem) {
    if (mounted) setState(() => _problem = problem);
  }

  Future<bool> _passwordLogin(String email, String password) async {
    _showProblem(null);
    try {
      await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
    } on FirebaseAuthException catch (e) {
      final message = passwordLoginFailureMessage(e.code);
      _showProblem(message ?? unexpectedProblemMessage);
      // 想定していない失敗は、エラーとして集める
      if (message == null) rethrow;
      return false;
    } catch (_) {
      _showProblem(unexpectedProblemMessage);
      rethrow;
    }
    return true;
  }

  Future<void> _googleLogin() async {
    _showProblem(null);
    try {
      await FirebaseAuth.instance.signInWithPopup(GoogleAuthProvider());
    } on FirebaseAuthException catch (e) {
      if (popupDismissedCodes.contains(e.code)) return;
      final message = googleLoginFailureMessage(e.code);
      _showProblem(message ?? unexpectedProblemMessage);
      // 想定していない失敗は、エラーとして集める
      if (message == null) rethrow;
    } catch (_) {
      _showProblem(unexpectedProblemMessage);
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
              problem: _problem,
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

const _tooManyRequestsMessage =
    'ログインの試行回数が上限に達しました。しばらく時間をおいてから、もう一度ログインしてください。';
