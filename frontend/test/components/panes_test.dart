import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:nocsis/components/panes.dart';
import 'package:nocsis/components/floating_snack_bar_scope.dart';
import 'package:nocsis/themes/app.dart';

const _paneKey = Key('pane');

Future<void> showSnackBarInPaneAt(WidgetTester tester, double width) async {
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: lightTheme,
      builder: (context, child) => FloatingSnackBarScope(child: child!),
      home: Scaffold(
        appBar: AppBar(),
        body: Panes(
          navigation: NavigationRail(
            selectedIndex: 0,
            labelType: NavigationRailLabelType.all,
            destinations: const [
              NavigationRailDestination(
                icon: Icon(Symbols.home),
                label: Text('ホーム'),
              ),
              NavigationRailDestination(
                icon: Icon(Symbols.settings),
                label: Text('設定'),
              ),
            ],
          ),
          children: [
            Expanded(
              child: Pane(
                key: _paneKey,
                child: Builder(
                  builder: (context) => TextButton(
                    onPressed: () => ScaffoldMessenger.of(context)
                        .showSnackBar(const SnackBar(content: Text('保存しました。'))),
                    child: const Text('出す'),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  await tester.tap(find.text('出す'));
  await tester.pumpAndSettle();
}

Rect snackBarRect(WidgetTester tester) => tester.getRect(
  find
      .descendant(of: find.byType(SnackBar), matching: find.byType(Material))
      .first,
);

void main() {
  for (final width in [700.0, 1440.0]) {
    testWidgets('幅 $width: SnackBar をナビゲーションの前でなく面の下に出す', (tester) async {
      await showSnackBarInPaneAt(tester, width);

      final pane = tester.getRect(find.byKey(_paneKey));
      final snackBar = snackBarRect(tester);
      expect(snackBar.left, greaterThanOrEqualTo(pane.left));
      expect(snackBar.right, lessThanOrEqualTo(pane.right));
      expect(snackBar.bottom, lessThanOrEqualTo(pane.bottom));
      expect(snackBar.center.dx, moreOrLessEquals(pane.center.dx));
    });
  }

  testWidgets('面が広いときは、幅を 600 までにする', (tester) async {
    await showSnackBarInPaneAt(tester, 1440);

    expect(snackBarRect(tester).width, 600);
  });
}
