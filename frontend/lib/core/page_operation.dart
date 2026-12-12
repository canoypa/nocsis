import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/page_body.dart';
import 'package:nocsis/providers/pending_operations.dart';

/// 画面での操作 [operation] を送る。結果が出るまで画面から離れるのを待たせ、
/// 失敗したら見出しの直下に知らせる。成功したかを返す
Future<bool> runPageOperation(
  BuildContext context,
  Future<bool> Function() operation,
) async {
  PageBody.clearProblem(context);
  final operations = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(pendingOperationsProvider);
  final succeeded = await operations.run(operation);
  if (!succeeded && context.mounted) PageBody.showProblem(context);
  return succeeded;
}
