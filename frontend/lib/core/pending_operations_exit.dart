import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/providers/pending_operations.dart';

/// 画面のルートの onExit から呼ぶ。送っている途中の操作の結果を待ち、
/// どれかが失敗していたら、失敗を見せるためにその画面に留まる
Future<bool> settleBeforeExit(BuildContext context) =>
    ProviderScope.containerOf(
      context,
      listen: false,
    ).read(pendingOperationsProvider).settle();
