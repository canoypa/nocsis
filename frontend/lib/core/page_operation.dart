import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/page_body.dart';
import 'package:nocsis/providers/pending_operations.dart';

/// 画面での操作の結果
enum OperationOutcome {
  succeeded,

  /// 入力の誤りで受け付けられなかった。画面が欄のエラーに出す
  rejected,

  /// 予期しない失敗。見出しの直下に知らせる
  failed,
}

/// 画面での操作 [operation] を送る。結果が出るまで画面から離れるのを待たせ、
/// 予期しない失敗なら見出しの直下に知らせる
Future<OperationOutcome> runPageOperationOutcome(
  BuildContext context,
  Future<OperationOutcome> Function() operation,
) async {
  PageBody.clearProblem(context);
  final operations = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(pendingOperationsProvider);
  final exitRequests = operations.exitRequests;
  late OperationOutcome outcome;
  await operations.run(() async {
    outcome = await operation();
    return outcome == OperationOutcome.succeeded;
  });
  if (!context.mounted) return outcome;
  if (ModalRoute.of(context) case final route?) {
    _leaving[route] = operations.exitRequests != exitRequests;
  }
  if (outcome == OperationOutcome.failed) PageBody.showProblem(context);
  return outcome;
}

final _leaving = Expando<bool>();

/// 直前の操作を送っている間に、← やブラウザの戻るで画面から離れようとしたか。
/// 成功したら、画面から移る先はその行き先に任せる
bool isLeavingPage(BuildContext context) {
  final route = ModalRoute.of(context);
  return route != null && (_leaving[route] ?? false);
}

/// 受け付けられないことの無い操作を、[runPageOperationOutcome] で送る。成功したかを返す
Future<bool> runPageOperation(
  BuildContext context,
  Future<bool> Function() operation,
) async =>
    await runPageOperationOutcome(
      context,
      () async => await operation()
          ? OperationOutcome.succeeded
          : OperationOutcome.failed,
    ) ==
    OperationOutcome.succeeded;

/// ダイアログでの操作 [operation] を行う。結果が出るまでダイアログを閉じさせない。
/// 失敗はダイアログが `BasicDialog` の `problem` で出す
Future<bool> runDialogOperation(
  BuildContext context,
  Future<bool> Function() operation,
) => ProviderScope.containerOf(
  context,
  listen: false,
).read(pendingOperationsProvider).run(operation);
