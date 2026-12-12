import 'dart:async';

import 'package:chopper/chopper.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:nocsis/core/client_commit.dart';
import 'package:nocsis/generated/api_client/api.swagger.dart';
import 'package:nocsis/providers/firebase.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'api_client.g.dart';

// E2E で kDebugMode に頼らない。デバッグビルドは本番と別のコンパイラで作られるため、
// 本番と同じ wasm のビルドで backend を指せるよう --dart-define で上書きできるようにする。
const _apiBaseUrlOverride = String.fromEnvironment('API_BASE_URL');

/// backend の URL。エラーの報告など、認証の要らない送り先でも使う
final String apiBaseUrl = _apiBaseUrlOverride.isNotEmpty
    ? _apiBaseUrlOverride
    : kDebugMode
    ? 'http://localhost:8080'
    : Uri.base.origin;

class FirebaseAuthInterceptor implements Interceptor {
  final FirebaseAuth auth;

  FirebaseAuthInterceptor(this.auth);

  @override
  FutureOr<Response<BodyType>> intercept<BodyType>(
    Chain<BodyType> chain,
  ) async {
    final user = auth.currentUser;
    if (user == null) {
      throw Exception('User not authenticated');
    }

    final token = await user.getIdToken();
    if (token == null) {
      throw Exception('Failed to get auth token');
    }

    final request = chain.request.copyWith(
      headers: {...chain.request.headers, 'Authorization': 'Bearer $token'},
    );
    return chain.proceed(request);
  }
}

/// 返事を待つ上限を越えたら、[TimeoutException] で失敗にする
class TimeoutInterceptor implements Interceptor {
  TimeoutInterceptor([this.limit = const Duration(seconds: 60)]);

  final Duration limit;

  @override
  FutureOr<Response<BodyType>> intercept<BodyType>(Chain<BodyType> chain) =>
      Future.value(chain.proceed(chain.request)).timeout(limit);
}

@riverpod
Future<Api> apiClient(Ref ref) async {
  final auth = ref.watch(firebaseAuthProvider);

  return Api.create(
    baseUrl: Uri.parse(apiBaseUrl),
    interceptors: [
      // 先頭に置き、トークンを取る間も上限に含める
      TimeoutInterceptor(),
      FirebaseAuthInterceptor(auth),
      clientCommitInterceptor(buildCommit),
    ],
  );
}
