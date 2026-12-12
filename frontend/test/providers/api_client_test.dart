import 'dart:async';

import 'package:chopper/chopper.dart' as chopper;
import 'package:fake_async/fake_async.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nocsis/generated/api_client/api.swagger.dart';
import 'package:nocsis/providers/api_client.dart';

class _FakeUser extends Fake implements User {
  _FakeUser(this.token);

  final String token;

  @override
  Future<String?> getIdToken([bool forceRefresh = false]) async => token;
}

class _FakeAuth extends Fake implements FirebaseAuth {
  String? token;

  @override
  User? get currentUser => switch (token) {
    final token? => _FakeUser(token),
    null => null,
  };
}

void main() {
  group('FirebaseAuthInterceptor', () {
    late _FakeAuth auth;
    late List<String?> authorizations;
    late Api api;

    setUp(() {
      auth = _FakeAuth();
      authorizations = [];
      api = Api.create(
        baseUrl: Uri.parse('http://backend.test'),
        httpClient: MockClient((request) async {
          authorizations.add(request.headers['Authorization']);
          return http.Response('', 404);
        }),
        interceptors: [FirebaseAuthInterceptor(auth)],
      );
    });

    test('呼び出すたびに、その時のユーザーのトークンを付ける', () async {
      auth.token = 'token-1';
      await api.apiV1MeGet();
      auth.token = 'token-2';
      await api.apiV1MeGet();

      expect(authorizations, ['Bearer token-1', 'Bearer token-2']);
    });

    test('ログインしていないときは送らない', () async {
      await expectLater(api.apiV1MeGet(), throwsException);

      expect(authorizations, isEmpty);
    });
  });

  test('返事が上限までに来なければ、時間切れで失敗にする', () {
    fakeAsync((async) {
      final api = Api.create(
        baseUrl: Uri.parse('http://backend.test'),
        httpClient: MockClient((_) => Completer<http.Response>().future),
        interceptors: [TimeoutInterceptor(const Duration(seconds: 60))],
      );
      Object? failure;
      api.apiV1MeGet().catchError((Object error) {
        failure = error;
        return chopper.Response<Me>(http.Response('', 599), null);
      });

      async.elapse(const Duration(seconds: 59));
      expect(failure, isNull);
      async.elapse(const Duration(seconds: 1));
      expect(failure, isA<TimeoutException>());
    });
  });

  test('トークンを取る間も、上限に含める', () {
    fakeAsync((async) {
      final api = Api.create(
        baseUrl: Uri.parse('http://backend.test'),
        httpClient: MockClient((_) async => http.Response('', 404)),
        interceptors: [
          TimeoutInterceptor(const Duration(seconds: 60)),
          FirebaseAuthInterceptor(_HangingAuth()),
        ],
      );
      Object? failure;
      api.apiV1MeGet().catchError((Object error) {
        failure = error;
        return chopper.Response<Me>(http.Response('', 599), null);
      });

      async.elapse(const Duration(seconds: 60));
      expect(failure, isA<TimeoutException>());
    });
  });
}

class _HangingUser extends Fake implements User {
  @override
  Future<String?> getIdToken([bool forceRefresh = false]) =>
      Completer<String?>().future;
}

class _HangingAuth extends Fake implements FirebaseAuth {
  @override
  User? get currentUser => _HangingUser();
}
