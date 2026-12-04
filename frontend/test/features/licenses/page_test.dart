import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/features/licenses/page.dart';

void main() {
  tearDown(LicenseRegistry.reset);

  testWidgets('登録されたパッケージのライセンスをすべて並べる', (tester) async {
    tester.view.physicalSize = const Size(1280, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // 本物の LicenseRegistry もファイルを読みながら少しずつ流す
    LicenseRegistry.addLicense(() async* {
      for (final package in ['package_a', 'package_b', 'package_c']) {
        await Future<void>.delayed(const Duration(seconds: 1));
        yield LicenseEntryWithLineBreaks([package], '$package の条文');
      }
    });

    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: LicensesPage())),
    );
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(seconds: 1));
    }

    expect(find.text('package_a'), findsOneWidget);
    expect(find.text('package_b'), findsOneWidget);
    expect(find.text('package_c'), findsOneWidget);
  });
}
