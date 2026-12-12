import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'pending_operations.g.dart';

/// 送っている途中の操作。結果が出るまで、操作した画面から離れさせないために数える
class PendingOperations {
  /// 例外で終わったものは失敗として数える。例外そのものは [run] を呼んだ側に返す
  final _running = <Future<bool>>{};

  /// [operation] を送っている途中として数える。成功したかを返す
  Future<bool> run(Future<bool> Function() operation) {
    final future = operation();
    final settled = future.then((s) => s, onError: (_) => false);
    _running.add(settled);
    settled.whenComplete(() => _running.remove(settled));
    return future;
  }

  int _settling = 0;

  /// 画面から離れようとして、[settle] で結果を待っているか
  bool get settling => _settling > 0;

  /// 送っている途中の操作の結果を待つ。どれも成功したかを返す
  Future<bool> settle() async {
    _settling++;
    try {
      final results = await Future.wait(_running.toList());
      return results.every((succeeded) => succeeded);
    } finally {
      _settling--;
    }
  }
}

@Riverpod(keepAlive: true)
PendingOperations pendingOperations(Ref ref) => PendingOperations();
