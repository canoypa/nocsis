import 'dart:async';

import 'package:chopper/chopper.dart' show Response;
import 'package:nocsis/core/unexpected_failure.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/components/problem_notice.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/features/settings/reauthentication_redirect.dart';
import 'package:nocsis/features/settings/replace_google_account_dialog.dart';
import 'package:nocsis/core/dialog.dart';
import 'package:nocsis/features/settings/auth_time_provider.dart';
import 'package:nocsis/features/settings/google_account_token_provider.dart';
import 'package:nocsis/features/settings/user_provider.dart';
import 'package:nocsis/features/settings/google_account_swap_provider.dart';

/// 連携する Google アカウントを差し替える。
/// 画面やダイアログが閉じたあとも続くので、使うものは始める前に受け取っておく
class GoogleAccountReplacement {
  final ProviderContainer _container;
  final ScaffoldMessengerState _messenger;
  final NavigatorState _navigator;

  GoogleAccountReplacement.of(BuildContext context)
    : _container = ProviderScope.containerOf(context, listen: false),
      _messenger = ScaffoldMessenger.of(context),
      _navigator = Navigator.of(context, rootNavigator: true);

  GoogleAccountSwapStateNotifier get _swapState =>
      _container.read(googleAccountSwapStateProvider.notifier);

  GoogleAccountSwapProblemNotifier get _problem =>
      _container.read(googleAccountSwapProblemProvider.notifier);

  /// アカウントを選ぶところから始める。最近ログインしていなければ、連携のダイアログで先にログインし直してもらう
  Future<void> start() async {
    _problem.set(null);
    _swapState.set(GoogleAccountSwapState.choosing);
    try {
      if (!loggedInRecently(_container.read(authTimeProvider).value)) {
        unawaited(_openDialog());
        return;
      }

      // ポップアップは押した直後にしか開けないので、アカウント選択より前に await しない
      final accessToken = await _container.read(
        pickGoogleAccountTokenProvider,
      )();
      if (accessToken == null) return;

      await _submit(accessToken);
    } finally {
      _swapState.set(GoogleAccountSwapState.idle);
    }
  }

  /// 選んだアカウントに差し替える
  Future<void> submit(String accessToken) async {
    try {
      await _submit(accessToken);
    } finally {
      _swapState.set(GoogleAccountSwapState.idle);
    }
  }

  Future<void> _submit(String accessToken) async {
    _problem.set(null);
    _swapState.set(GoogleAccountSwapState.replacing);
    try {
      final Response response;
      try {
        final client = await _container.read(apiClientProvider.future);
        response = await client.apiV1MeGoogleAccountPut(
          body: GoogleAccountPutJson(accessToken: accessToken),
        );
      } catch (error, stack) {
        reportUnexpected(error, stack);
        _problem.set(unexpectedProblemMessage);
        return;
      }

      // 選んでいる間にログインから時間がたったときは、ログインし直すところからやり直す
      if (response.statusCode == 403 &&
          response.bodyString.contains('requires-recent-login')) {
        unawaited(_openDialog());
        return;
      }
      if (response.statusCode == 409 &&
          response.bodyString.contains('linked-to-another-user')) {
        _problem.set(
          '選択した Google アカウントは、すでに別のユーザーと連携されています。別の Google アカウントを選択してください。',
        );
        return;
      }
      if (!succeededOrReport(response)) {
        _problem.set(unexpectedProblemMessage);
        return;
      }

      await _container.read(authenticatedUserProvider).reload();
      _container.invalidate(currentUserProvider);
      _messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('Google の連携を変更しました。')));
    } finally {
      _swapState.set(GoogleAccountSwapState.choosing);
    }
  }

  Future<void> _openDialog() async {
    // 開いた画面やダイアログはもう閉じているかもしれないので、アプリ全体の Navigator の上に開く
    final context = _navigator.overlay!.context;
    // 連携を変えるのにログインし直しが要ったときに開くので、いつも先に求める。
    // ログインからの時間で省くと、端末の時計がずれているときに、backend が拒むのに省き続ける
    if (!await reauthenticate(context) || !context.mounted) return;
    await showHistoryDialog(
      context,
      builder: (_) => const ReplaceGoogleAccountDialog(),
    );
  }
}
