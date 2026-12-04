/// 何度も間違えて、しばらく受け付けられなくなったときの文
const tooManyRequestsMessage = '試行回数が多すぎます。しばらくしてからもう一度お試しください。';

/// 利用者がポップアップを閉じたときの失敗
const popupDismissedCodes = {'popup-closed-by-user', 'cancelled-popup-request'};

/// 入力したメールアドレスとパスワードが、アカウントと合わないときの失敗
const wrongCredentialCodes = {
  'invalid-credential',
  'wrong-password',
  'user-mismatch',
  'user-not-found',
  'invalid-email',
};
