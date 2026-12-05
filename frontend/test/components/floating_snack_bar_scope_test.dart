import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/floating_snack_bar_scope.dart';
import 'package:nocsis/themes/app.dart';

Future<void> showSnackBarAt(WidgetTester tester, double width) async {
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: lightTheme,
      builder: (context, child) => FloatingSnackBarScope(child: child!),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                ScaffoldMessenger.of(context)
                    .showSnackBar(const SnackBar(content: Text('保存しました。'))),
            child: const Text('出す'),
          ),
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
  testWidgets('狭い画面では、左右を空けて横いっぱいに浮かせる', (tester) async {
    await showSnackBarAt(tester, 390);

    final rect = snackBarRect(tester);
    expect(rect.left, 15);
    expect(rect.right, 390 - 15);
    expect(rect.bottom, lessThan(800));
  });

  testWidgets('広い画面では、幅 600 で中央にそろえる', (tester) async {
    await showSnackBarAt(tester, 1440);

    final rect = snackBarRect(tester);
    expect(rect.width, 600);
    expect(rect.center.dx, 720);
  });
}
