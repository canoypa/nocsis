import 'package:nocsis/core/unexpected_failure.dart';
import 'package:collection/collection.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/login_form.dart';
import 'package:nocsis/components/problem_notice.dart';
import 'package:nocsis/core/auth_failure.dart';
import 'package:nocsis/core/window_size_class.dart';
import 'package:nocsis/providers/reauthentication.dart';
import 'package:nocsis/features/settings/user_provider.dart';
import 'package:go_router/go_router.dart';
import 'package:nocsis/core/in_app_navigation.dart';

/// 操作が本人確認を求めたときに、その画面の上に開く。確かめられたら、開いた画面へ戻る
class ReauthenticationPage extends ConsumerStatefulWidget {
  /// 開いている本人確認の画面の数。閉じる動きが終わり、画面が片付いたときに減る
  static final ValueListenable<int> openCount = _openCount;
  static final _openCount = ValueNotifier<int>(0);

  const ReauthenticationPage({super.key});

  @override
  ConsumerState<ReauthenticationPage> createState() =>
      _ReauthenticationPageState();
}

class _ReauthenticationPageState extends ConsumerState<ReauthenticationPage> {
  String? _problem;
  String? _passwordError;

  @override
  void initState() {
    super.initState();
    ReauthenticationPage._openCount.value++;
  }

  /// 本人確認を求めた画面へ戻る
  void _close() => leaveToParent(
    context,
    goParent: () => GoRouter.of(context).go(
      GoRouterState.of(context).uri.path
          .replaceFirst(RegExp(r'/reauthenticate$'), ''),
    ),
  );

  @override
  void dispose() {
    ReauthenticationPage._openCount.value--;
    super.dispose();
  }

  void _showError({String? problem, String? password}) {
    if (!mounted) return;
    setState(() {
      _problem = problem;
      _passwordError = password;
    });
  }

  /// ログインし直している間に戻られても、開いた画面には知らせる
  void _onReauthenticated(ReauthenticationNotifier reauthentication) {
    reauthentication.complete();
    if (mounted) _close();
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
    _showError();
    try {
      await user.reauthenticateWithPopup(provider);
    } on FirebaseAuthException catch (e, stack) {
      if (popupDismissedCodes.contains(e.code)) return;
      final message = switch (e.code) {
        'user-mismatch' => '現在ログインしている Google アカウントを選択してください。',
        'too-many-requests' => tooManyRequestsMessage,
        _ => null,
      };
      _showError(problem: message ?? unexpectedProblemMessage);
      if (message == null) reportUnexpected(e, stack);
      return;
    } catch (error, stack) {
      _showError(problem: unexpectedProblemMessage);
      reportUnexpected(error, stack);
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
    _showError();
    try {
      await user.reauthenticateWithCredential(credential);
    } on FirebaseAuthException catch (e, stack) {
      if (wrongCredentialCodes.contains(e.code)) {
        _showError(password: 'パスワードが正しくありません。');
        return false;
      }
      final tooMany = e.code == 'too-many-requests';
      _showError(
        problem: tooMany ? tooManyRequestsMessage : unexpectedProblemMessage,
      );
      if (!tooMany) reportUnexpected(e, stack);
      return false;
    } catch (error, stack) {
      _showError(problem: unexpectedProblemMessage);
      reportUnexpected(error, stack);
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
          onPressed: _close,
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
              problem: _problem,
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
