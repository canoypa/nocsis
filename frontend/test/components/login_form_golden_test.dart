// 字形の描き方が OS で違い、macOS で撮った画像は CI の ubuntu と合わない
@TestOn('linux')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/login_form.dart';
import 'package:nocsis/themes/app.dart';

import '../helpers/app_fonts.dart';

void main() {
  setUpAll(loadAppFonts);

  const sizes = {'compact': Size(400, 800), 'expanded': Size(1280, 800)};

  for (final MapEntry(key: size, value: viewSize) in sizes.entries) {
    testWidgets('$size ログインに失敗したとき', (tester) async {
      tester.view.physicalSize = viewSize;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: lightTheme,
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: LoginForm(
                problem: 'メールアドレスまたはパスワードが正しくありません。',
                onGoogleLogin: () {},
                onPasswordLogin: (_, _) async => false,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/login_form_${size}_problem.png'),
      );
    });
  }
}
