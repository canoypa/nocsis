// 字形の描き方が OS で違い、macOS で撮った画像は CI の ubuntu と合わない
@TestOn('linux')
library;

import 'dart:async';

import 'package:chopper/chopper.dart' as chopper;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';

import '../../../helpers/app_fonts.dart';
import 'test_app.dart';

void main() {
  late WeatherTestApp app;

  setUpAll(() async {
    await loadAppFonts();
    registerFallbackValue(const GroupPatchJson());
  });
  setUp(() => app = WeatherTestApp());
  tearDown(() => app.dispose());

  for (final (name, size) in [
    ('compact', const Size(412, 915)),
    ('expanded', const Size(1280, 900)),
  ]) {
    testWidgets('保存されている地点 ($name)', (tester) async {
      await app.pump(tester, size: size);

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/saved_$name.png'),
      );
    });

    testWidgets('市区町村を打って候補を出したとき ($name)', (tester) async {
      await app.pump(tester, size: size);
      await clearPrefecture(tester);
      await typeMunicipality(tester, '府中');

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/options_$name.png'),
      );
    });

    testWidgets('読み込んでいるとき ($name)', (tester) async {
      when(
        () => app.mockApi.apiV1MunicipalitiesGet(),
      ).thenAnswer((_) => Completer<chopper.Response<Municipalities>>().future);
      await app.pump(tester, size: size, settle: false);
      await tester.pump(const Duration(milliseconds: 500));

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/loading_$name.png'),
      );
    });

    testWidgets('読み込めなかったとき ($name)', (tester) async {
      when(() => app.mockApi.apiV1MunicipalitiesGet())
          .thenAnswer((_) async => response(500));
      await app.pump(tester, size: size);

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/error_$name.png'),
      );
    });

    testWidgets('保存できなかったとき ($name)', (tester) async {
      when(
        () => app.mockApi.apiV1GroupsIdPatch(
          id: 'g1',
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => response(500));
      await app.pump(tester, size: size);
      await clearPrefecture(tester);
      await typeMunicipality(tester, '札幌');
      await tester.tap(find.widgetWithText(MenuItemButton, '札幌市'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/save_error_$name.png'),
      );
    });
  }
}
