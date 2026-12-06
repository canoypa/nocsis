import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/core/stack_navigation.dart';

void main() {
  late GoRouter router;
  late List<MethodCall> reported;

  setUp(() => GoRouter.optionURLReflectsImperativeAPIs = true);
  tearDown(() => GoRouter.optionURLReflectsImperativeAPIs = false);

  Widget screen(String name) => Builder(
    builder: (context) => Scaffold(
      appBar: AppBar(
        title: Text(name),
        leading: IconButton(
          tooltip: '戻る',
          icon: const Icon(Symbols.arrow_back),
          onPressed: () => leaveScreen(context, '/'),
        ),
      ),
      body: Column(
        children: [
          TextButton(
            onPressed: () => goWithinStack(context, '/area/b'),
            child: const Text('中で移る'),
          ),
        ],
      ),
    ),
  );

  Future<void> pumpApp(WidgetTester tester, String initialLocation) async {
    reported = [];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.navigation,
      (call) async {
        reported.add(call);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.navigation,
        null,
      ),
    );
    router = GoRouter(
      initialLocation: initialLocation,
      routes: [
        GoRoute(path: '/', builder: (_, _) => screen('トップ')),
        GoRoute(path: '/origin', builder: (_, _) => screen('開いた元')),
        GoRoute(path: '/area/a', builder: (_, _) => screen('A')),
        GoRoute(path: '/area/b', builder: (_, _) => screen('B')),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
  }

  String location() => router.routeInformationProvider.value.uri.path;

  testWidgets('積んで開いた画面の URL を出し、戻るボタンで開いた元へ戻る', (tester) async {
    await pumpApp(tester, '/origin');

    router.push('/area/a');
    await tester.pumpAndSettle();
    expect(location(), '/area/a');

    await tester.tap(find.byTooltip('戻る'));
    await tester.pumpAndSettle();
    expect(find.text('開いた元'), findsOneWidget);
    expect(location(), '/origin');
  });

  testWidgets('積んだ画面の中で移っても開いた元は残り、ブラウザの履歴を増やさない', (tester) async {
    await pumpApp(tester, '/origin');
    router.push('/area/a');
    await tester.pumpAndSettle();
    reported.clear();

    await tester.tap(find.text('中で移る'));
    await tester.pumpAndSettle();
    expect(find.text('B'), findsOneWidget);
    expect(location(), '/area/b');
    final update = reported.singleWhere(
      (call) => call.method == 'routeInformationUpdated',
    );
    expect((update.arguments as Map)['replace'], isTrue);

    await tester.tap(find.byTooltip('戻る'));
    await tester.pumpAndSettle();
    expect(find.text('開いた元'), findsOneWidget);
  });

  testWidgets('URL で直接開いた画面の戻るボタンは、その画面を持つ親へ移る', (tester) async {
    await pumpApp(tester, '/area/a');

    await tester.tap(find.byTooltip('戻る'));
    await tester.pumpAndSettle();
    expect(find.text('トップ'), findsOneWidget);
    expect(location(), '/');
  });

  testWidgets('URL で直接開いた画面の中では、ふつうに移って履歴を積む', (tester) async {
    await pumpApp(tester, '/area/a');
    reported.clear();

    await tester.tap(find.text('中で移る'));
    await tester.pumpAndSettle();
    expect(location(), '/area/b');
    final update = reported.singleWhere(
      (call) => call.method == 'routeInformationUpdated',
    );
    expect((update.arguments as Map)['replace'], isFalse);
  });
}
