// 字形の描き方が OS で違い、macOS で撮った画像は CI の ubuntu と合わない
@TestOn('linux')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/basic_dialog.dart';
import 'package:nocsis/components/page_body.dart';
import 'package:nocsis/themes/app.dart';

import '../helpers/app_fonts.dart';

class _Page extends StatefulWidget {
  const _Page();

  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => PageBody.showProblem(context),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: PageBody(
          title: '見出し',
          description: '画面の説明。',
          children: [
            PageSection(
              title: '区画',
              children: [
                const TextField(decoration: InputDecoration(labelText: '名前')),
                FilledButton(onPressed: () {}, child: const Text('保存')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

void main() {
  setUpAll(loadAppFonts);

  Future<void> pump(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(412, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: lightTheme,
        home: home,
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('画面の見出しの直下に出す', (tester) async {
    await pump(tester, const _Page());

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/problem_notice_page.png'),
    );
  });

  testWidgets('ダイアログの見出しの直下に出す', (tester) async {
    await pump(
      tester,
      Scaffold(
        body: BasicDialog(
          title: '見出し',
          problem: true,
          content: const TextField(
            decoration: InputDecoration(labelText: '名前'),
          ),
          actions: [
            const BasicDialogCancelButton(),
            TextButton(onPressed: () {}, child: const Text('保存')),
          ],
        ),
      ),
    );

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/problem_notice_dialog.png'),
    );
  });
}
