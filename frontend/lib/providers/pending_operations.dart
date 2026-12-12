import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'pending_operations.g.dart';

/// 送っている途中の操作。結果が出るまで、操作した画面から離れさせないために数える
class PendingOperations {
  final _running = <Future<bool>>{};

  /// [operation] を送っている途中として数える。成功したかを返す
  Future<bool> run(Future<bool> Function() operation) {
    final future = operation();
    _running.add(future);
    future.whenComplete(() => _running.remove(future));
    return future;
  }

  /// 送っている途中の操作の結果を待つ。どれも成功したかを返す
  Future<bool> settle() async {
    final results = await Future.wait(_running.toList());
    return results.every((succeeded) => succeeded);
  }
}

@Riverpod(keepAlive: true)
PendingOperations pendingOperations(Ref ref) => PendingOperations();
