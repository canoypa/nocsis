import 'package:chopper/chopper.dart' show Response;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/features/settings/user_provider.dart';
import 'package:nocsis/features/settings/google_account_swap_provider.dart';

enum ReplaceGoogleAccountResult { replaced, cancelled, requiresRecentLogin }

/// 選んだアカウントに連携を差し替える
Future<ReplaceGoogleAccountResult> submitGoogleAccount(
  ProviderContainer container,
  ScaffoldMessengerState messenger,
  String accessToken,
) async {
  final swapState = container.read(googleAccountSwapStateProvider.notifier);
  swapState.set(GoogleAccountSwapState.replacing);
  try {
    final Response response;
    try {
      final client = await container.read(apiClientProvider.future);
      response = await client.apiV1MeGoogleAccountPut(
        body: GoogleAccountPutJson(accessToken: accessToken),
      );
    } catch (_) {
      _show(messenger, _failure('連携を変更できませんでした。'));
      rethrow;
    }

    if (response.statusCode == 403 &&
        response.bodyString.contains('requires-recent-login')) {
      return ReplaceGoogleAccountResult.requiresRecentLogin;
    }
    if (response.statusCode == 409 &&
        response.bodyString.contains('linked-to-another-user')) {
      _show(messenger, _failure('この Google アカウントはすでに別のユーザーと連携されています。'));
      return ReplaceGoogleAccountResult.cancelled;
    }
    if (!response.isSuccessful) {
      _show(messenger, _failure('連携を変更できませんでした。'));
      throw Exception('Google account replace failed: ${response.statusCode}');
    }

    await container.read(authenticatedUserProvider).reload();
    container.invalidate(currentUserProvider);
    _show(messenger, const SnackBar(content: Text('Google の連携を変更しました。')));
    return ReplaceGoogleAccountResult.replaced;
  } finally {
    swapState.set(GoogleAccountSwapState.choosing);
  }
}

/// Web では自動で消えると読み終える前に消えることがあるので、閉じるまで出しておく。
/// 成功は Google の行に新しいアカウントが出るので、自動で消してよい
SnackBar _failure(String message) => SnackBar(
  content: Text(message),
  behavior: SnackBarBehavior.floating,
  showCloseIcon: true,
  persist: true,
);

/// 失敗は閉じるまで残るので、次に伝えることが後ろに並んで見えなくならないよう、先に閉じる
void _show(ScaffoldMessengerState messenger, SnackBar snackBar) {
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(snackBar);
}
