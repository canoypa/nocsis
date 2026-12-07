import 'package:collection/collection.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/login_form.dart';
import 'package:nocsis/core/auth_failure.dart';
import 'package:nocsis/core/window_size_class.dart';
import 'package:nocsis/providers/reauthentication.dart';
import 'package:nocsis/features/settings/user_provider.dart';
import 'package:go_router/go_router.dart';
import 'package:nocsis/core/browser_history.dart';

/// 操作が本人確認を求めたときに、その画面の上に開く。確かめられたら、開いた画面へ戻る
class ReauthenticationPage extends ConsumerStatefulWidget {
  /// 開いている本人確認の画面の数。閉じる動きが終わり、画面が片付いたときに減る
  static final ValueListenable<int> openCount = _openCount;
  static final _openCount = ValueNotifier<int>(0);

  /// アプリの中から開いた。閉じるときは、開いたときに積んだ履歴を戻す
  static var openedInApp = false;

  const ReauthenticationPage({super.key});

  @override
  ConsumerState<ReauthenticationPage> createState() =>
      _ReauthenticationPageState();
}

class _ReauthenticationPageState extends ConsumerState<ReauthenticationPage> {
  String? _googleError;
  String? _passwordError;

  @override
  void initState() {
    super.initState();
    ReauthenticationPage._openCount.value++;
    ReauthenticationPage.openedInApp = false;
  }

  /// 開いた画面へ戻る。pop で閉じると閉じた形が新しい履歴に積まれ、ブラウザの戻るで本人確認が
  /// 開き直すので、アプリの中から開いたときは、開いたときに積んだ履歴を戻す。
  /// URL を直接開いたときは、戻る先がこのアプリの外かもしれないので pop する
  void _close() {
    if (_closing) return;
    _closing = true;
    if (_openedInApp && backInBrowserHistory()) return;
    final router = GoRouter.of(context);
    if (router.canPop()) {
      router.pop();
    } else {
      _closing = false;
    }
  }

  /// アプリの中から開いたかは、開いたときに受け取っておく。閉じる動きの間に次の本人確認が開くことがある
  final _openedInApp = ReauthenticationPage.openedInApp;
  var _closing = false;

  @override
  void dispose() {
    ReauthenticationPage._openCount.value--;
    super.dispose();
  }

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
    try {
      await user.reauthenticateWithPopup(provider);
    } on FirebaseAuthException catch (e) {
      if (popupDismissedCodes.contains(e.code)) return;
      final message = switch (e.code) {
        'user-mismatch' => '現在ログインしている Google アカウントを選択してください。',
        'too-many-requests' => _tooManyRequestsMessage,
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
      final message = wrongCredentialCodes.contains(e.code)
          ? 'パスワードが正しくありません。'
          : e.code == 'too-many-requests'
          ? _tooManyRequestsMessage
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

const _tooManyRequestsMessage = '試行回数が多すぎます。しばらくしてからもう一度お試しください。';
