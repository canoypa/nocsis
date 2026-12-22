import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/basic_dialog.dart';
import 'package:nocsis/components/problem_notice.dart';

void main() {
  Future<void> pump(WidgetTester tester, {required bool problem}) =>
      tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BasicDialog(
              title: '見出し',
              problem: problem,
              content: const TextField(
                decoration: InputDecoration(labelText: '名前'),
              ),
              actions: [TextButton(onPressed: () {}, child: const Text('保存'))],
            ),
          ),
        ),
      );

  testWidgets('失敗は見出しと入力欄のあいだに出し、そこへフォーカスを移す', (tester) async {
    await pump(tester, problem: true);
    await tester.pumpAndSettle();

    final title = tester.getTopLeft(find.text('見出し')).dy;
    final problem = tester.getTopLeft(find.text(unexpectedProblemMessage)).dy;
    final field = tester.getTopLeft(find.byType(TextField)).dy;
    expect(title < problem && problem < field, isTrue);
    expect(
      Focus.of(tester.element(find.text(unexpectedProblemMessage))).hasFocus,
      isTrue,
    );
  });

  testWidgets('失敗が無ければ出さない', (tester) async {
    await pump(tester, problem: false);
    await tester.pumpAndSettle();

    expect(find.text(unexpectedProblemMessage), findsNothing);
  });

  testWidgets('一度収まらなくなっても、元の高さに戻れば、中身はスクロールしない', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Future<double> pumpWithHeight(double height) async {
      tester.view.physicalSize = Size(800, height);
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: BasicDialog(
              title: '見出し',
              content: SizedBox(height: 280, child: Text('中身')),
              actions: [],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position
          .maxScrollExtent;
    }

    await pumpWithHeight(1000);
    // ダイアログがちょうど入る画面の高さ。上下に 24 ずつ空く
    final surface = find.descendant(
      of: find.byType(Dialog),
      matching: find.byType(Material),
    );
    final fits = tester.getSize(surface.first).height + 48;
    expect(await pumpWithHeight(fits), 0);
    expect(await pumpWithHeight(fits - 100), greaterThan(0));

    expect(await pumpWithHeight(fits), 0);
  });

  testWidgets('文字を拡大しても、中身の左端を見出しとそろえる', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pump(tester, problem: false);
    await tester.pumpAndSettle();

    expect(
      tester.getTopLeft(find.byType(TextField)).dx,
      tester.getTopLeft(find.text('見出し')).dx,
    );
  });

  testWidgets('失敗を出しても、入力中の文字は残る', (tester) async {
    await pump(tester, problem: false);
    await tester.enterText(find.byType(TextField), '先生 花');

    await pump(tester, problem: true);
    await tester.pumpAndSettle();

    expect(find.text('先生 花'), findsOneWidget);
  });
}
