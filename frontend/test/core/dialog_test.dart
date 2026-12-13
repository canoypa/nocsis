import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/core/dialog.dart';

void main() {
  late GoRouter router;
  late List<MethodCall> reported;
  String? returned;

  Future<void> pumpApp(WidgetTester tester) async {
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
      initialLocation: '/page',
      routes: [
        GoRoute(
          path: '/page',
          builder: (context, state) => Scaffold(
            appBar: AppBar(
              actions: [
                TextButton(
                  onPressed: () async {
                    returned = await showHistoryDialog<String>(
                      context,
                      builder: (context) => TextButton(
                        onPressed: () => Navigator.pop(context, '選んだ値'),
                        child: const Text('選ぶ'),
                      ),
                    );
                  },
                  child: const Text('選ぶダイアログを開く'),
                ),
                TextButton(
                  onPressed: () => showHistoryBottomSheet(
                    context,
                    builder: (context) => TextButton(
                      onPressed: () => showHistoryDialog(
                        context,
                        builder: (context) =>
                            const AlertDialog(content: Text('重ねたダイアログ')),
                      ),
                      child: const Text('シート'),
                    ),
                  ),
                  child: const Text('シートを開く'),
                ),
              ],
            ),
            body: TextButton(
              onPressed: () => showHistoryDialog(
                context,
                builder: (context) => AlertDialog(
                  content: const Text('ダイアログ'),
                  actions: [
                    TextButton(
                      onPressed: () => context.push('/over'),
                      child: const Text('上に開く'),
                    ),
                    TextButton(
                      onPressed: () => closeDialog(context),
                      child: const Text('閉じる'),
                    ),
                  ],
                ),
              ),
              child: const Text('開く'),
            ),
          ),
        ),
        GoRoute(
          path: '/over',
          builder: (context, state) => const Scaffold(body: Text('上の画面')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
  }

  /// ブラウザの戻るは、戻った先の履歴の URL と state を、新しく作って渡してくる
  void browserBackTo(RouteInformation entry) =>
      router.routeInformationProvider.didPushRouteInformation(
        RouteInformation(uri: entry.uri, state: entry.state),
      );

  testWidgets('開くと、今と同じ URL と state の履歴をブラウザに1つ積む', (tester) async {
    await pumpApp(tester);
    final before = router.routeInformationProvider.value;
    reported.clear();

    await tester.tap(find.text('開く'));
    await tester.pumpAndSettle();

    final pushed = reported.singleWhere(
      (call) => call.method == 'routeInformationUpdated',
    );
    expect(pushed.arguments, {
      'uri': before.uri.toString(),
      'state': before.state,
      'replace': false,
    });
    expect(router.routeInformationProvider.value.uri.path, '/page');
  });

  testWidgets('ブラウザの戻るで、下の画面は残したままダイアログだけを閉じる', (tester) async {
    await pumpApp(tester);
    final before = router.routeInformationProvider.value;
    await tester.tap(find.text('開く'));
    await tester.pumpAndSettle();

    browserBackTo(before);
    await tester.pumpAndSettle();

    expect(find.text('ダイアログ'), findsNothing);
    expect(find.text('開く'), findsOneWidget);
  });

  testWidgets('ダイアログの上に画面を開いても、ダイアログは閉じない', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('開く'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('上に開く'));
    await tester.pumpAndSettle();

    expect(find.text('上の画面'), findsOneWidget);
    expect(find.text('ダイアログ', skipOffstage: false), findsOneWidget);
  });

  testWidgets('上に開いた画面からブラウザの戻るで戻ると、上の画面だけが閉じる', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('開く'));
    await tester.pumpAndSettle();
    final withDialog = router.routeInformationProvider.value;
    await tester.tap(find.text('上に開く'));
    await tester.pumpAndSettle();

    browserBackTo(withDialog);
    await tester.pumpAndSettle();

    expect(find.text('上の画面'), findsNothing);
    expect(find.text('ダイアログ'), findsOneWidget);
  });

  testWidgets('ブラウザでなければ、閉じるボタンでそのまま閉じる', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('開く'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('閉じる'));
    await tester.pumpAndSettle();

    expect(find.text('ダイアログ'), findsNothing);
  });

  testWidgets('中身が自分で pop して閉じると、渡した値を返す', (tester) async {
    await pumpApp(tester);
    returned = null;
    await tester.tap(find.text('選ぶダイアログを開く'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('選ぶ'));
    await tester.pumpAndSettle();

    expect(find.text('選ぶ'), findsNothing);
    expect(returned, '選んだ値');
  });

  testWidgets('ブラウザの戻るで、下の画面は残したままボトムシートだけを閉じる', (tester) async {
    await pumpApp(tester);
    final before = router.routeInformationProvider.value;
    await tester.tap(find.text('シートを開く'));
    await tester.pumpAndSettle();

    browserBackTo(before);
    await tester.pumpAndSettle();

    expect(find.text('シート'), findsNothing);
    expect(find.text('開く'), findsOneWidget);
  });

  testWidgets('シートの上のダイアログは、ブラウザの戻るでダイアログ、シートの順に閉じる', (tester) async {
    await pumpApp(tester);
    final before = router.routeInformationProvider.value;
    await tester.tap(find.text('シートを開く'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('シート'));
    await tester.pumpAndSettle();

    browserBackTo(before);
    await tester.pumpAndSettle();

    expect(find.text('重ねたダイアログ'), findsNothing);
    expect(find.text('シート'), findsOneWidget);

    browserBackTo(before);
    await tester.pumpAndSettle();

    expect(find.text('シート'), findsNothing);
  });
}
