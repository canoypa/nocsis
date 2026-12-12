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
}
