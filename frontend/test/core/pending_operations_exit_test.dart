import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/core/pending_operations_exit.dart';
import 'package:nocsis/providers/pending_operations.dart';

void main() {
  late ProviderContainer container;
  late GoRouter router;

  setUp(() {
    container = ProviderContainer();
    router = GoRouter(
      initialLocation: '/form',
      routes: [
        GoRoute(
          path: '/form',
          onExit: (context, state) => settleBeforeExit(context),
          builder: (context, state) => const Text('フォーム'),
        ),
        GoRoute(path: '/other', builder: (context, state) => const Text('ほか')),
      ],
    );
  });
  tearDown(() {
    router.dispose();
    container.dispose();
  });

  Future<void> pump(WidgetTester tester) => tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(routerConfig: router),
    ),
  );

  /// ブラウザの戻ると同じく、履歴から別の URL へ移る
  void browserBack() => unawaited(
    router.routeInformationProvider.didPushRouteInformation(
      RouteInformation(uri: Uri.parse('/other')),
    ),
  );

  for (final (name, leave) in [
    ('アプリの中で', (GoRouter router) => router.go('/other')),
    ('ブラウザの戻るで', (GoRouter _) => browserBack()),
  ]) {
    testWidgets('$name離れようとしたら、送っている途中の操作の結果を待つ', (tester) async {
      await pump(tester);
      final saving = Completer<bool>();
      unawaited(
        container.read(pendingOperationsProvider).run(() => saving.future),
      );

      leave(router);
      await tester.pumpAndSettle();
      expect(find.text('フォーム'), findsOneWidget);

      saving.complete(true);
      await tester.pumpAndSettle();
      expect(find.text('ほか'), findsOneWidget);
    });

    testWidgets('$name離れようとしても、失敗したらその画面に留まる', (tester) async {
      await pump(tester);
      final saving = Completer<bool>();
      unawaited(
        container.read(pendingOperationsProvider).run(() => saving.future),
      );

      leave(router);
      await tester.pumpAndSettle();
      saving.complete(false);
      await tester.pumpAndSettle();

      expect(find.text('フォーム'), findsOneWidget);
      expect(router.routeInformationProvider.value.uri.path, '/form');
    });
  }
}
