import 'package:flutter_test/flutter_test.dart';
import 'package:nocsis/core/auth_failure.dart';
import 'package:nocsis/features/login/login_failure.dart';

void main() {
  group('passwordLoginFailureMessage', () {
    test('アカウントが無いときとパスワードが違うときを同じ文にする', () {
      final messages = {
        for (final code in [
          'invalid-credential',
          'user-not-found',
          'wrong-password',
          'invalid-email',
        ])
          passwordLoginFailureMessage(code),
      };

      expect(messages, {'メールアドレスまたはパスワードが正しくありません。'});
    });

    test('何度も間違えたときは、しばらくしてから試すよう伝える', () {
      expect(
        passwordLoginFailureMessage('too-many-requests'),
        tooManyRequestsMessage,
      );
    });

    test('想定していない失敗は null', () {
      expect(passwordLoginFailureMessage('network-request-failed'), isNull);
    });
  });

  group('googleLoginFailureMessage', () {
    test('何度も間違えたときは、しばらくしてから試すよう伝える', () {
      expect(
        googleLoginFailureMessage('too-many-requests'),
        tooManyRequestsMessage,
      );
    });

    test('想定していない失敗は null', () {
      expect(googleLoginFailureMessage('internal-error'), isNull);
    });
  });
}
