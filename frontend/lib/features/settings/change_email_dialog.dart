import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nocsis/features/settings/user_provider.dart';
import 'package:nocsis/features/settings/reauthentication_redirect.dart';
import 'package:nocsis/components/basic_dialog.dart';
import 'package:nocsis/core/dialog.dart';

/// @ の前後に文字があるまで送信を押せない。形式の細かい誤りは、送ったあとに Firebase が返す
final _emailShape = RegExp(r'^[^@\s]+@[^@\s]+$');

class ChangeEmailDialog extends ConsumerStatefulWidget {
  /// 本人確認から戻って開き直したときの、入力していた値。確かめられて戻ったなら、開いたらそのまま続ける
  final ReauthenticationResume? resume;

  const ChangeEmailDialog({super.key, this.resume});

  @override
  ChangeEmailDialogState createState() => ChangeEmailDialogState();
}

class ChangeEmailDialogState extends ConsumerState<ChangeEmailDialog> {
  late final TextEditingController emailController = TextEditingController(
    text: widget.resume?.input,
  );

  bool _sending = false;
  String? _fieldError;
  String? _error;

  /// 確認メールを送ったアドレス。送ったあとは、送ったことを伝える中身に切り替える
  String? _sentTo;

  @override
  void initState() {
    super.initState();
    if (widget.resume?.reauthenticated ?? false) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final user = ref.read(currentUserProvider);
        if (mounted && user != null) _send(user);
      });
    }
  }

  @override
  void dispose() {
    emailController.dispose();
    super.dispose();
  }

  bool get _canSend =>
      !_sending && _emailShape.hasMatch(emailController.text.trim());

  Future<void> _send(User currentUser) async {
    final email = emailController.text.trim();
    setState(() {
      _sending = true;
      _fieldError = null;
      _error = null;
    });

    try {
      await currentUser.verifyBeforeUpdateEmail(email);
    } on FirebaseAuthException catch (error) {
      // 使われているアドレスでも送れたときと同じに見せ、ほかのアカウントがあるかを漏らさない
      if (error.code != 'email-already-in-use') {
        final requiresRecentLogin = error.code == 'requires-recent-login';
        final invalidEmail = error.code == 'invalid-email';
        if (mounted) {
          if (requiresRecentLogin) {
            requestReauthentication(context, emailController.text);
          }
          setState(() {
            _sending = false;
            if (invalidEmail) {
              _fieldError = 'メールアドレスの形式が正しくありません。';
            } else if (!requiresRecentLogin) {
              _error = _sendFailed;
            }
          });
        }
        // 想定していない失敗は、エラーとして集める
        if (!requiresRecentLogin && !invalidEmail) rethrow;
        return;
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _sending = false;
          _error = _sendFailed;
        });
      }
      rethrow;
    }

    if (!mounted) return;
    setState(() {
      _sending = false;
      _sentTo = email;
    });
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);

    if (user == null) {
      return const SizedBox.shrink();
    }

    final sentTo = _sentTo;
    if (sentTo != null) {
      return BasicDialog(
        title: '確認メールを送信しました',
        content: BasicDialogSupportingText(
          '$sentTo 宛てのメールに記載されたリンクから、変更を完了してください。',
        ),
        actions: [
          TextButton(
            onPressed: () => closeDialog(context),
            child: const Text('閉じる'),
          ),
        ],
      );
    }

    return BasicDialog(
      title: 'メールアドレスを変更する',
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 24,
        children: [
          const BasicDialogSupportingText(
            '新しいメールアドレスに確認メールを送信します。メールに記載されたリンクから、変更を完了してください。',
          ),
          TextField(
            autofocus: true,
            controller: emailController,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            onChanged: (_) => setState(() {
              _fieldError = null;
              _error = null;
            }),
            onSubmitted: (_) {
              if (_canSend) _send(user);
            },
            decoration: InputDecoration(
              labelText: '新しいメールアドレス',
              errorText: _fieldError,
              suffixIcon: _fieldError == null
                  ? null
                  : const Icon(Symbols.error),
            ),
          ),
          if (_error case final error?) BasicDialogError(error),
        ],
      ),
      actions: [
        const BasicDialogCancelButton(),
        TextButton(
          onPressed: _canSend ? () => _send(user) : null,
          child: const Text('送信'),
        ),
      ],
    );
  }
}

const _sendFailed = '確認メールを送信できませんでした。しばらくしてからもう一度お試しください。';
