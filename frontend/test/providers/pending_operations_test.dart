import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nocsis/providers/pending_operations.dart';

void main() {
  test('送っている途中の操作が無ければ、待たずに成功を返す', () async {
    expect(await PendingOperations().settle(), isTrue);
  });

  test('送っている途中の操作の結果が出るまで待つ', () async {
    final operations = PendingOperations();
    final saving = Completer<bool>();
    unawaited(operations.run(() => saving.future));

    var settled = false;
    unawaited(operations.settle().then((_) => settled = true));
    await Future<void>.delayed(Duration.zero);
    expect(settled, isFalse);

    saving.complete(true);
    await Future<void>.delayed(Duration.zero);
    expect(settled, isTrue);
  });

  test('待っている間に始まった操作の結果も待つ', () async {
    final operations = PendingOperations();
    final first = Completer<bool>();
    final second = Completer<bool>();
    unawaited(operations.run(() => first.future));
    final settled = operations.settle();
    unawaited(operations.run(() => second.future));

    first.complete(true);
    await Future<void>.delayed(Duration.zero);
    second.complete(false);

    expect(await settled, isFalse);
  });

  test('待っている間に始まった操作が先に失敗しても、失敗を返す', () async {
    final operations = PendingOperations();
    final first = Completer<bool>();
    unawaited(operations.run(() => first.future));
    final settled = operations.settle();

    await operations.run(() async => false);
    first.complete(true);

    expect(await settled, isFalse);
  });

  test('どれかが失敗していたら、失敗を返す', () async {
    final operations = PendingOperations();
    unawaited(operations.run(() async => true));
    unawaited(operations.run(() async => false));

    expect(await operations.settle(), isFalse);
  });

  test('結果の出た操作は、次に待つときには数えない', () async {
    final operations = PendingOperations();
    await operations.run(() async => false);

    expect(await operations.settle(), isTrue);
  });

  test('例外で終わった操作は、失敗として待ち、例外は呼んだ側に返す', () async {
    final operations = PendingOperations();
    final saving = Completer<bool>();
    final result = operations.run(() => saving.future);
    final settled = operations.settle();

    saving.completeError(Exception('通信の失敗'));

    await expectLater(result, throwsException);
    expect(await settled, isFalse);
  });
}
