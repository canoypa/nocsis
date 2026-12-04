import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nocsis/features/settings/google_account_token.dart';

/// Google のアカウント選択を開き、選んだアカウントのアクセストークンを返す。
/// テストには Google のアカウント選択がないので差し替える
final pickGoogleAccountTokenProvider = Provider<Future<String?> Function()>(
  (ref) => pickGoogleAccountToken,
);
