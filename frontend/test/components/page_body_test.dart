import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/page_body.dart';
import 'package:nocsis/components/problem_notice.dart';

/// 画面と同じく、PageBody を組む State から失敗を出す
class _Page extends StatefulWidget {
  final int sections;
  final String description;
  final List<Widget> lead;

  const _Page({
    this.sections = 1,
    this.description = '説明',
    this.lead = const [],
  });

  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SingleChildScrollView(
        child: Column(
          children: [
            PageBody(
              title: 'ページ',
              description: widget.description,
              lead: widget.lead,
              children: [
                for (var i = 0; i < widget.sections; i++)
                  SizedBox(height: 400, child: Text('区画 $i')),
              ],
            ),
            FilledButton(
              onPressed: () => PageBody.showProblem(context),
              child: const Text('失敗させる'),
            ),
            TextButton(
              onPressed: () => PageBody.clearProblem(context),
              child: const Text('やり直す'),
            ),
          ],
        ),
      ),
    );
  }
}

void main() {
  Future<void> pump(
    WidgetTester tester, {
    int sections = 1,
    String description = '説明',
    List<Widget> lead = const [],
  }) => tester.pumpWidget(
    MaterialApp(
      home: _Page(sections: sections, description: description, lead: lead),
    ),
  );

  testWidgets('失敗を見出しと説明のまとまりの下に出す', (tester) async {
    await pump(tester);
    expect(find.text(unexpectedProblemMessage), findsNothing);

    await tester.tap(find.text('失敗させる'));
    await tester.pumpAndSettle();

    final title = tester.getTopLeft(find.text('ページ')).dy;
    final problem = tester.getTopLeft(find.text(unexpectedProblemMessage)).dy;
    final description = tester.getTopLeft(find.text('説明')).dy;
    expect(title < description && description < problem, isTrue);
  });

  testWidgets('失敗を出したら、そこへフォーカスを移す', (tester) async {
    await pump(tester);

    await tester.tap(find.text('失敗させる'));
    await tester.pumpAndSettle();

    final focused = FocusManager.instance.primaryFocus!.context!;
    expect(
      find.descendant(
        of: find.byWidget(focused.widget),
        matching: find.text(unexpectedProblemMessage),
      ),
      findsOneWidget,
    );
  });

  testWidgets('下で失敗しても、見出しが見えるところまで戻る', (tester) async {
    await pump(tester, sections: 5);
    await tester.scrollUntilVisible(find.text('失敗させる'), 200);
    expect(find.text('ページ').hitTestable(), findsNothing);

    await tester.tap(find.text('失敗させる'));
    await tester.pumpAndSettle();

    expect(find.text('ページ').hitTestable(), findsOneWidget);
    expect(find.text(unexpectedProblemMessage).hitTestable(), findsOneWidget);
  });

  testWidgets('やり直すときに消す', (tester) async {
    await pump(tester);
    await tester.tap(find.text('失敗させる'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('やり直す'));
    await tester.tap(find.text('やり直す'));
    await tester.pumpAndSettle();

    expect(find.text(unexpectedProblemMessage), findsNothing);
  });

  testWidgets('説明の下の URL やボタンより上に出す', (tester) async {
    await pump(tester, lead: const [Text('URL')]);
    await tester.ensureVisible(find.text('失敗させる'));

    await tester.tap(find.text('失敗させる'));
    await tester.pumpAndSettle();

    final problem = tester.getTopLeft(find.text(unexpectedProblemMessage)).dy;
    expect(problem, lessThan(tester.getTopLeft(find.text('URL')).dy));
  });

  testWidgets('見出しが画面より高くても、知らせが見えるところまでスクロールする', (tester) async {
    tester.view.physicalSize = const Size(800, 300);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pump(tester, sections: 5, description: '長い説明\n' * 20);
    await tester.scrollUntilVisible(find.text('失敗させる'), 200);

    await tester.tap(find.text('失敗させる'));
    await tester.pumpAndSettle();

    expect(find.text(unexpectedProblemMessage).hitTestable(), findsOneWidget);
  });
}
