import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'pending_operations.g.dart';

/// 処理中の操作。結果が出るまで、操作した画面から離れさせないために数える
class PendingOperations {
  /// 例外で終わったものは失敗として数える。例外そのものは [run] を呼んだ側に返す
  final _running = <Future<bool>>{};

  /// [operation] を処理中として数える。成功したかを返す
  Future<bool> run(Future<bool> Function() operation) {
    final future = operation();
    final settled = future.then((s) => s, onError: (_) => false).then((s) {
      if (!s) _failures++;
      return s;
    });
    _running.add(settled);
    settled.whenComplete(() => _running.remove(settled));
    return future;
  }

  int _failures = 0;

  /// 処理中の操作があるか
  bool get busy => _running.isNotEmpty;

  /// [settle] で結果を待ち始めた回数。操作の間に画面から離れようとしたかを、前後で比べて見分ける
  int get exitRequests => _exitRequests;
  int _exitRequests = 0;

  /// [settle] で結果を待っている途中か
  bool get settling => _settling > 0;
  int _settling = 0;

  /// 処理中の操作が無くなるまで、待つ間に始まった操作も含めて結果を待つ。どれも成功したかを返す。
  /// 失敗があれば、残りを待たずに返す
  Future<bool> settle() async {
    _exitRequests++;
    _settling++;
    // 待っている間に始まり、先に失敗して終わった操作は _running に残らないので、数の変化で見る
    final failures = _failures;
    while (busy && _failures == failures) {
      await Future.any(_running.toList());
    }
    _settling--;
    return _failures == failures;
  }
}

@Riverpod(keepAlive: true)
PendingOperations pendingOperations(Ref ref) => PendingOperations();
