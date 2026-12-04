import 'package:animations/animations.dart';
import 'package:collection/collection.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/login_form.dart';
import 'package:nocsis/routes/dialog_page.dart';
import 'package:nocsis/features/settings/dialog_form.dart';

/// 変更が再認証を求められたときだけ、変更のフォームを再認証の LoginForm に切り替える。
class ReauthenticationDialog extends StatefulWidget {
  final String title;
  final User currentUser;
  final bool reauthenticating;
  final Future<void> Function() onReauthenticated;
  final Widget form;

  const ReauthenticationDialog({
    super.key,
    required this.title,
    required this.currentUser,
    required this.reauthenticating,
    required this.onReauthenticated,
    required this.form,
  });

  @override
  State<ReauthenticationDialog> createState() => _ReauthenticationDialogState();
}

class _ReauthenticationDialogState extends State<ReauthenticationDialog> {
  /// 画面を回して幅が変わっても、入力中のフォームを作り直さない
  final _contentKey = GlobalKey();

  String? _googleError;
  String? _passwordError;

  @override
  Widget build(BuildContext context) {
    final content = KeyedSubtree(
      key: _contentKey,
      child: PageTransitionSwitcher(
        transitionBuilder: (child, primaryAnimation, secondaryAnimation) {
          return SharedAxisTransition(
            animation: primaryAnimation,
            secondaryAnimation: secondaryAnimation,
            transitionType: SharedAxisTransitionType.horizontal,
            fillColor: Colors.transparent,
            child: child,
          );
        },
        child: widget.reauthenticating ? _loginForm(context) : widget.form,
      ),
    );

    if (!isCompactDialog(context)) {
      return Dialog(backgroundColor: Colors.transparent, child: content);
    }
    return Dialog.fullscreen(
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: '閉じる',
            onPressed: () => closeDialog(context),
            icon: const Icon(Symbols.close),
          ),
        ),
        body: SafeArea(top: false, child: content),
      ),
    );
  }

  /// ログインできたら前の失敗を消す。あとでもう一度ログインを求めたときに残さない
  void _clearErrors() {
    if (!mounted) return;
    setState(() {
      _googleError = null;
      _passwordError = null;
    });
  }

  Widget _loginForm(BuildContext context) {
    return _ReauthenticationCard(
      child: LoginForm(
        title: widget.title,
        description: '続けるには、もう一度ログインしてください。',
        googleError: _googleError,
        passwordError: _passwordError,
        onGoogleLogin: () async {
          final googleEmail = widget.currentUser.providerData
              .firstWhereOrNull(
                (e) => e.providerId == GoogleAuthProvider.PROVIDER_ID,
              )
              ?.email;
          final provider = GoogleAuthProvider();
          if (googleEmail != null) {
            provider.setCustomParameters({'login_hint': googleEmail});
          }
          try {
            await widget.currentUser.reauthenticateWithPopup(provider);
          } on FirebaseAuthException catch (e) {
            if (_popupDismissed.contains(e.code)) return;
            final mismatch = e.code == 'user-mismatch';
            if (mounted) {
              setState(() {
                _passwordError = null;
                _googleError = mismatch
                    ? '今ログインしている Google アカウントを選んでください。'
                    : 'ログインできませんでした。';
              });
            }
            // 想定していない失敗は、エラーとして集める
            if (!mismatch) rethrow;
            return;
          }
          _clearErrors();
          await widget.onReauthenticated();
        },
        onPasswordLogin: (email, password) async {
          final credential = EmailAuthProvider.credential(
            email: email,
            password: password,
          );
          try {
            await widget.currentUser.reauthenticateWithCredential(credential);
          } on FirebaseAuthException catch (e) {
            final wrongCredential = _wrongCredential.contains(e.code);
            if (mounted) {
              setState(() {
                _googleError = null;
                _passwordError = wrongCredential
                    ? 'メールアドレスかパスワードが違います。'
                    : 'ログインできませんでした。';
              });
            }
            // 想定していない失敗は、エラーとして集める
            if (!wrongCredential) rethrow;
            return false;
          }
          _clearErrors();
          await widget.onReauthenticated();
          return true;
        },
      ),
    );
  }
}

/// 利用者がポップアップを閉じたときの失敗
const _popupDismissed = ['popup-closed-by-user', 'cancelled-popup-request'];

/// 入力したメールアドレスかパスワードが、今ログインしているアカウントと合わないときの失敗
const _wrongCredential = [
  'invalid-credential',
  'wrong-password',
  'user-mismatch',
  'user-not-found',
  'invalid-email',
];

/// 再認証の LoginForm にダイアログの面を付ける。
/// 狭い画面ではキーボードで高さが足りなくなるのでスクロールできるようにする。
class _ReauthenticationCard extends StatelessWidget {
  final Widget child;

  const _ReauthenticationCard({required this.child});

  @override
  Widget build(BuildContext context) {
    final compact = isCompactDialog(context);

    return Container(
      decoration: dialogSurface(context, compact: compact),
      // 全画面のときは幅いっぱいに広げる。Stack の中で中身の幅に縮まないようにする
      width: compact ? double.infinity : null,
      constraints: BoxConstraints(
        maxWidth: compact ? double.infinity : LoginForm.maxWidth + 48,
      ),
      child: SingleChildScrollView(
        padding: compact ? compactDialogPadding : const EdgeInsets.all(24),
        child: child,
      ),
    );
  }
}
