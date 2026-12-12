import 'dart:async';

import 'package:chopper/chopper.dart' as chopper;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:nocsis/core/unexpected_failure.dart';

chopper.Response<Object?> _response(int status) => chopper.Response(
  http.Response(
    '',
    status,
    request: http.Request(
      'PATCH',
      Uri.parse('https://nocsis.app/api/v1/groups/g1?x=1'),
    ),
  ),
  null,
);

void main() {
  late List<Object> sent;

  setUp(() {
    sent = [];
    sendUnexpectedFailure = (error, _) => sent.add(error);
  });
  tearDown(() => sendUnexpectedFailure = (_, _) {});

  test('想定していない例外を送る', () {
    reportUnexpected(StateError('壊れた'), StackTrace.current);

    expect(sent, [isA<StateError>()]);
  });

  test('通信の失敗は送らない', () {
    for (final error in [
      http.ClientException('XMLHttpRequest error.'),
      TimeoutException('時間切れ'),
      FirebaseAuthException(code: 'network-request-failed'),
    ]) {
      reportUnexpected(error, StackTrace.current);
    }

    expect(sent, isEmpty);
  });

  test('扱っていないステータスは、メソッドとパスを添えて送る。5xx は backend が送るので送らない', () {
    expect(succeededOrReport(_response(200)), isTrue);
    expect(succeededOrReport(_response(503)), isFalse);
    expect(succeededOrReport(_response(400)), isFalse);

    expect(sent.map((e) => e.toString()), [
      'UnexpectedResponse: 400 PATCH /api/v1/groups/g1',
    ]);
  });

  test('想定しているステータスは送らない', () {
    expect(succeededOrReport(_response(409), expected: {409}), isFalse);

    expect(sent, isEmpty);
  });

  test('成功なのに本文が無いときは、そう分かるように送る', () {
    reportUnexpectedResponse(_response(200));

    expect(sent.single.toString(), endsWith('without body'));
  });

  test('読み込みの失敗を送る', () async {
    final failing = FutureProvider<int>((ref) => throw StateError('読めない'));
    final container = ProviderContainer(
      observers: const [ReportProviderFailures()],
      retry: (_, _) => null,
    );
    addTearDown(container.dispose);

    await expectLater(container.read(failing.future), throwsStateError);

    expect(sent, [isA<StateError>()]);
  });
}
