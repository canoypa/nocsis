// 字形の描き方が OS で違い、macOS で撮った画像は CI の ubuntu と合わない
@TestOn('linux')
library;

import 'dart:async';

import 'package:chopper/chopper.dart' as chopper;
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';

import '../../../helpers/app_fonts.dart';
import 'test_app.dart';

void main() {
  late DaydutyTestApp app;

  setUpAll(() async {
    await loadAppFonts();
    registerFallbackValue(
      DaydutySkipCreateJson(date: DateTime(2000), member: ''),
    );
    registerFallbackValue(
      DaydutySwapCreateJson(
        date: DateTime(2000),
        member: '',
        partner: DaydutySwapCreateJson$Partner(
          date: DateTime(2000),
          member: '',
        ),
      ),
    );
  });
  setUp(() => app = DaydutyTestApp());
  tearDown(() => app.dispose());

  for (final (name, size) in [
    ('compact', const Size(412, 915)),
    ('expanded', const Size(1280, 900)),
  ]) {
    testWidgets('予定 ($name)', (tester) async {
      // 変更が重なった日と日直のない日を含める
      app.answer(response(200, changed()));
      await app.pump(tester, size: size);

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/schedule_$name.png'),
      );
    });

    testWidgets('日直のない日が長く続くとき ($name)', (tester) async {
      app.answer(response(200, longBreak(from: DateTime(2026, 12, 12))));
      await app.pump(tester, size: size);

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/schedule_long_break_$name.png'),
      );
    });

    testWidgets('折り畳んだ日直のない日を押したとき ($name)', (tester) async {
      app.answer(response(200, longBreak(from: DateTime(2026, 12, 12))));
      await app.pump(tester, size: size);
      await tester.tap(find.text('冬休み'));
      await tester.pumpAndSettle();

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/schedule_long_break_opened_$name.png'),
      );
    });

    testWidgets('長い日直のない日の途中に日直を追加したとき ($name)', (tester) async {
      app.answer(
        response(
          200,
          longBreak(from: DateTime(2026, 12, 12), breakRows: [9, added, 4]),
        ),
      );
      await app.pump(tester, size: size);

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/schedule_long_break_duty_$name.png'),
      );
    });

    testWidgets('折り畳んだ日直のない日を押している間 ($name)', (tester) async {
      app.answer(response(200, longBreak(from: DateTime(2026, 12, 12))));
      await app.pump(tester, size: size);
      final press = await tester.startGesture(
        tester.getCenter(find.text('冬休み')),
      );
      // スクロールではなく押したと決まってから、波紋が広がりきるまで待つ
      await tester.pump(kPressTimeout);
      await tester.pump(const Duration(milliseconds: 500));

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/schedule_long_break_pressed_$name.png'),
      );
      await press.up();
      await tester.pumpAndSettle();
    });

    testWidgets('今日から日直のない日が長く続くとき ($name)', (tester) async {
      app.answer(response(200, longBreak(from: today)));
      await app.pump(tester, size: size);

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/schedule_long_break_today_$name.png'),
      );
    });

    testWidgets('続けて並ぶ休みの理由が長いとき ($name)', (tester) async {
      final rows = longBreak(from: DateTime(2026, 12, 12), breakRows: [9, 14]);
      app.answer(response(200, rows.withReasons(['創立記念日と入学試験にともなう休み', '冬休み'])));
      await app.pump(tester, size: size);

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/schedule_long_break_reasons_$name.png'),
      );
    });

    testWidgets('日直のない日が長く続くときに入れ替える人を選ぶとき ($name)', (tester) async {
      app.answer(response(200, longBreak()));
      await app.pump(tester, size: size, path: '$location/2026-12-14/swap');

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/swap_long_break_$name.png'),
      );
    });

    testWidgets('予定を読み込んでいるとき ($name)', (tester) async {
      app.answerWith(
        () => Completer<chopper.Response<DaydutySchedule>>().future,
      );
      await app.pump(tester, size: size, settle: false);
      await tester.pump(const Duration(milliseconds: 500));

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/schedule_loading_$name.png'),
      );
    });

    testWidgets('予定を読み込んでいるときに入れ替える人を選ぶとき ($name)', (tester) async {
      app.answerWith(
        () => Completer<chopper.Response<DaydutySchedule>>().future,
      );
      await app.pump(
        tester,
        size: size,
        path: '$location/2026-12-14/swap',
        settle: false,
      );
      await tester.pump(const Duration(milliseconds: 500));

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/swap_loading_$name.png'),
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

    testWidgets('日を押したとき ($name)', (tester) async {
      await app.pump(tester, size: size);
      await tester.tap(find.text('テスト 四郎'));
      await tester.pumpAndSettle();

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/day_sheet_$name.png'),
      );
    });

    testWidgets('変更が重なった日を押したとき ($name)', (tester) async {
      app.answer(response(200, changed()));
      await app.pump(tester, size: size);
      await tester.tap(find.text('テスト 二郎').first);
      await tester.pumpAndSettle();

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/day_sheet_changed_$name.png'),
      );
    });

    testWidgets('日直のない日を押したとき ($name)', (tester) async {
      app.answer(response(200, changed()));
      await app.pump(tester, size: size);
      await tester.tap(find.text('日直なし（週末）').first);
      await tester.pumpAndSettle();

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/day_sheet_no_duty_$name.png'),
      );
    });

    testWidgets('スキップしたとき ($name)', (tester) async {
      when(
        () => app.mockApi.apiV1GroupsGroupIdDaydutySkipsPost(
          groupId: 'g1',
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async {
        app.answer(response(200, skipped()));
        return response(201, const DaydutyRecord(id: 'r1'));
      });
      await app.pump(tester, size: size);
      await tester.tap(find.text('テスト 四郎'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('テスト 四郎を今回だけスキップする'));
      await tester.pumpAndSettle();

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/skipped_$name.png'),
      );
    });

    testWidgets('スキップできなかったとき ($name)', (tester) async {
      when(
        () => app.mockApi.apiV1GroupsGroupIdDaydutySkipsPost(
          groupId: 'g1',
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => response(500));
      await app.pump(tester, size: size);
      await tester.tap(find.text('テスト 四郎'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('テスト 四郎を今回だけスキップする'));
      await tester.pumpAndSettle();

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/skip_failed_$name.png'),
      );
    });

    testWidgets('入れ替える人を選ぶとき ($name)', (tester) async {
      await app.pump(tester, size: size);
      await tester.tap(find.text('テスト 四郎'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('テスト 四郎をほかの日の人と入れ替える'));
      await tester.pumpAndSettle();

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/swap_$name.png'),
      );
    });

    testWidgets('入れ替えを送っているとき ($name)', (tester) async {
      when(
        () => app.mockApi.apiV1GroupsGroupIdDaydutySwapsPost(
          groupId: 'g1',
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) => Completer<chopper.Response<DaydutyRecord>>().future);
      await app.pump(tester, size: size, path: '$location/2026-12-14/swap');
      await tester.tap(find.text('テスト 六郎').last);
      await tester.pumpAndSettle();

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/swap_sending_$name.png'),
      );
    });

    testWidgets('入れ替えると日直をしない日に当たるとき ($name)', (tester) async {
      when(
        () => app.mockApi.apiV1GroupsGroupIdDaydutySwapsPost(
          groupId: 'g1',
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => response(422));
      await app.pump(tester, size: size, path: '$location/2026-12-14/swap');
      await tester.tap(find.text('テスト 六郎').last);
      await tester.pumpAndSettle();

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/swap_blocked_$name.png'),
      );
    });
  }

  testWidgets('折り畳んだ日直のない日にマウスを乗せたとき', (tester) async {
    app.answer(response(200, longBreak(from: DateTime(2026, 12, 12))));
    await app.pump(tester, size: const Size(1280, 900));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.text('冬休み')));
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/schedule_long_break_hovered_expanded.png'),
    );
  });

  testWidgets('折り畳んだ日直のない日にフォーカスしたとき', (tester) async {
    app.answer(response(200, longBreak(from: DateTime(2026, 12, 12))));
    await app.pump(tester, size: const Size(1280, 900));
    final focusManager = FocusManager.instance;
    final strategy = focusManager.highlightStrategy;
    focusManager.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
    addTearDown(() => focusManager.highlightStrategy = strategy);
    Focus.of(tester.element(find.text('冬休み'))).requestFocus();
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/schedule_long_break_focused_expanded.png'),
    );
  });
}
