import 'package:nocsis/core/unexpected_failure.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nocsis/components/page_body.dart';
import 'package:nocsis/components/subpage_scaffold.dart';
import 'package:nocsis/core/page_operation.dart';
import 'package:nocsis/features/settings/item_navigation.dart';
import 'package:nocsis/features/settings/reauthentication_redirect.dart';
import 'package:nocsis/features/settings/user_provider.dart';

/// @ の前後に文字があるまで送信を押せない。形式の細かい誤りは、送ったあとに Firebase が返す
final _emailShape = RegExp(r'^[^@\s]+@[^@\s]+$');

/// メールアドレスを変更する画面
class SettingsEmailPage extends ConsumerStatefulWidget {
  const SettingsEmailPage({super.key});

  @override
  ConsumerState<SettingsEmailPage> createState() => _SettingsEmailPageState();
}

class _SettingsEmailPageState extends ConsumerState<SettingsEmailPage> {
  final _email = TextEditingController();
  bool _sending = false;
  String? _error;

  bool get _canSend => !_sending && _emailShape.hasMatch(_email.text.trim());

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _send(User user) async {
    final email = _email.text.trim();
    setState(() {
      _sending = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);

    String? rejected;
    Object? unexpected;
    StackTrace? stackTrace;
    final outcome = await runPageOperationOutcome(context, () async {
      try {
        await user.verifyBeforeUpdateEmail(email);
        return OperationOutcome.succeeded;
      } on FirebaseAuthException catch (error, stack) {
        switch (error.code) {
          // 使われているアドレスでも送れたときと同じに見せ、ほかのアカウントがあるかを漏らさない
          case 'email-already-in-use':
            return OperationOutcome.succeeded;
          case 'requires-recent-login' || 'invalid-email':
            rejected = error.code;
            return OperationOutcome.rejected;
        }
        (unexpected, stackTrace) = (error, stack);
        return OperationOutcome.failed;
      } catch (error, stack) {
        (unexpected, stackTrace) = (error, stack);
        return OperationOutcome.failed;
      }
    });

    if (outcome == OperationOutcome.succeeded) {
      // 変更はメールのリンクを開くまで終わらない。Web では自動で消えると読み終える前に消えることがあるので、閉じるまで出しておく
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('$email に確認メールを送信しました。'),
            showCloseIcon: true,
            persist: true,
          ),
        );
      if (mounted && !isLeavingPage(context)) leaveSettingsItem(context);
      return;
    }

    if (rejected == 'requires-recent-login' && mounted) {
      // 入っている間にログインから時間がたった。入力はこの画面に残したまま確かめ、押し直してもらう
      await reauthenticate(context);
    }
    if (mounted) {
      setState(() {
        _sending = false;
        if (rejected == 'invalid-email') _error = 'メールアドレスの形式が正しくありません。';
      });
    }
    if (unexpected case final error?) reportUnexpected(error, stackTrace!);
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authenticatedUserProvider);

    return SubpageScaffold(
      onBack: () => leaveSettingsItem(context),
      child: PageBody(
        title: 'メールアドレスの変更',
        description: '新しいメールアドレスに確認メールを送信します。メールに記載されたリンクから、変更を完了してください。',
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 24,
            children: [
              TextField(
                controller: _email,
                autofocus: true,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                onChanged: (_) => setState(() => _error = null),
                onSubmitted: (_) {
                  if (_canSend) _send(user);
                },
                decoration: InputDecoration(
                  labelText: '新しいメールアドレス',
                  errorText: _error,
                ),
              ),
              FilledButton(
                onPressed: _canSend ? () => _send(user) : null,
                child: const Text('送信'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
