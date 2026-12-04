import 'package:nocsis/core/auth_failure.dart';

/// メールアドレスとパスワードでのログインの失敗に出す文。想定していない失敗は null
String? passwordLoginFailureMessage(String code) => switch (code) {
  // アカウントがあるかを分からせないため、無いときとパスワードが違うときを同じ文にする
  _ when wrongCredentialCodes.contains(code) => 'メールアドレスまたはパスワードが正しくありません。',
  'too-many-requests' => tooManyRequestsMessage,
  _ => null,
};

/// Google でのログインの失敗に出す文。想定していない失敗は null
String? googleLoginFailureMessage(String code) => switch (code) {
  'too-many-requests' => tooManyRequestsMessage,
  _ => null,
};
