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

/// ログインの試行が続いて Firebase が断ったときの文。ログインと本人確認で同じにする
const tooManyRequestsMessage = 'ログインの試行回数が上限に達しました。しばらくしてからもう一度お試しください。';
