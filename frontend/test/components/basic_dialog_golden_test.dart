// 字形の描き方が OS で違い、macOS で撮った画像は CI の ubuntu と合わない
@TestOn('linux')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/basic_dialog.dart';
import 'package:nocsis/themes/app.dart';

import '../helpers/app_fonts.dart';

void main() {
  setUpAll(loadAppFonts);

  Future<void> pump(WidgetTester tester, {required int options}) async {
    tester.view.physicalSize = const Size(412, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: lightTheme,
        home: Scaffold(
          body: BasicDialog(
            title: '見出し',
            content: Column(
              children: [
                for (var i = 1; i <= options; i++)
                  ListTile(title: Text('項目 $i')),
              ],
            ),
            actions: [
              const BasicDialogCancelButton(),
              TextButton(onPressed: () {}, child: const Text('保存')),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('中身が収まらないときは、見出しとボタンとの境目に線を引く', (tester) async {
    await pump(tester, options: 20);

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/basic_dialog_scrolls.png'),
    );
  });

  testWidgets('中身が減って収まれば、線を引かない', (tester) async {
    await pump(tester, options: 20);
    await pump(tester, options: 3);

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/basic_dialog_fits.png'),
    );
  });
}
