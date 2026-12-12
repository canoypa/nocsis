import 'dart:async';

import 'package:chopper/chopper.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

/// API がコードの扱っていないステータスを返した
class UnexpectedResponse implements Exception {
  UnexpectedResponse(Response<Object?> response)
    : status = response.statusCode,
      method = response.base.request?.method ?? '',
      path = response.base.request?.url.path ?? '';

  final int status;
  final String method;
  final String path;

  @override
  String toString() =>
      'UnexpectedResponse: $status $method $path'
      '${status < 300 ? ' without body' : ''}';
}

/// 思いがけない失敗の送り先。main で Error Reporting への送り先を入れる
void Function(Object error, StackTrace stack) sendUnexpectedFailure = (_, _) {};

/// 思いがけない失敗を開発者に送る。
///
/// 通信の失敗は送らない。利用者の環境で起きるもので、直す手がかりにならない。
/// 5xx は backend が報告しているので送らない
void reportUnexpected(Object error, StackTrace stack) {
  if (_isNetworkFailure(error)) return;
  if (error is UnexpectedResponse && error.status >= 500) return;
  sendUnexpectedFailure(error, stack);
}

/// 返事が成功かを返す。成功でなく、[expected] にも無いステータスなら、扱っていないものとして送る
bool succeededOrReport(
  Response<Object?> response, {
  Set<int> expected = const {},
}) {
  if (response.isSuccessful) return true;
  if (!expected.contains(response.statusCode)) {
    reportUnexpectedResponse(response);
  }
  return false;
}

/// 扱っていないステータスの返事を送る
void reportUnexpectedResponse(Response<Object?> response) =>
    reportUnexpected(UnexpectedResponse(response), StackTrace.current);

bool _isNetworkFailure(Object error) => switch (error) {
  http.ClientException() || TimeoutException() => true,
  FirebaseAuthException(code: 'network-request-failed') => true,
  _ => false,
};

/// 読み込みの失敗を送る
final class ReportProviderFailures extends ProviderObserver {
  const ReportProviderFailures();

  @override
  void providerDidFail(
    ProviderObserverContext context,
    Object error,
    StackTrace stackTrace,
  ) => reportUnexpected(error, stackTrace);
}
