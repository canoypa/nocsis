// 字形の描き方が OS で違い、macOS で撮った画像は CI の ubuntu と合わない
@TestOn('linux')
library;

import 'dart:async';

import 'package:chopper/chopper.dart' as chopper;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';

import '../../../helpers/app_fonts.dart';
import 'test_app.dart';

void main() {
  late DaydutyTestApp app;

  setUpAll(loadAppFonts);
  setUp(() => app = DaydutyTestApp());
  tearDown(() => app.dispose());

  for (final (name, size) in [
    ('compact', const Size(412, 915)),
    ('expanded', const Size(1280, 900)),
  ]) {
    testWidgets('予定 ($name)', (tester) async {
      await app.pump(tester, size: size);

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/schedule_$name.png'),
      );
    });

    testWidgets('予定を読み込んでいるとき ($name)', (tester) async {
      app.answerWith(() => Completer<chopper.Response<DaydutyDays>>().future);
      await app.pump(tester, size: size, settle: false);
      await tester.pump(const Duration(milliseconds: 500));

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/schedule_loading_$name.png'),
      );
    });

    testWidgets('生徒がいないとき ($name)', (tester) async {
      app
        ..answer(response(200, schedule(members: (_) => [])))
        ..answerStudents([]);
      await app.pump(tester, size: size);

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/schedule_no_students_$name.png'),
      );
    });

    testWidgets('予定を読み込めなかったとき ($name)', (tester) async {
      app.answer(response(500));
      await app.pump(tester, size: size);

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/schedule_error_$name.png'),
      );
    });
  }
}
