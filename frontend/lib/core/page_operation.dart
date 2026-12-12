import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/page_body.dart';
import 'package:nocsis/core/in_app_navigation.dart';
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
  late OperationOutcome outcome;
  await operations.run(() async {
    outcome = await operation();
    return outcome == OperationOutcome.succeeded;
  });
  if (!context.mounted) return outcome;
  // 送っている間に離れようとしていても、失敗したら画面に留まる
  if (outcome != OperationOutcome.succeeded) cancelLeavingToParent(context);
  if (outcome == OperationOutcome.failed) PageBody.showProblem(context);
  return outcome;
}

/// 送っている間に、← やブラウザの戻るで画面から離れ始めたか。
/// 成功したら、画面から移る先はその行き先に任せる
bool isLeavingPage(BuildContext context) =>
    isLeavingToParent(context) ||
    ProviderScope.containerOf(
      context,
      listen: false,
    ).read(pendingOperationsProvider).settling;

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
