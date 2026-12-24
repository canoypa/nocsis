import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocsis/components/notice_text.dart';
import 'package:nocsis/components/problem_notice.dart';
import 'package:nocsis/features/console/dayduty/schedule_provider.dart'
    show scheduleProvider;
import 'package:nocsis/generated/api_client/api.models.swagger.dart';

import 'package:nocsis/routes/router.dart';

import 'test_app.dart';

void main() {
  late DaydutyTestApp app;

  setUpAll(
    () =>
        registerFallbackValue(DaydutyAdditionCreateJson(date: DateTime(2000))),
  );
  setUp(() => app = DaydutyTestApp());
  tearDown(() => app.dispose());

  testWidgets('URL を開くと日直の画面に留まる', (tester) async {
    await app.pump(tester);

    expect(app.currentLocation, location);
    expect(find.text('予定'), findsOneWidget);
  });

  // 設定が後から現れると、下の予定が動く
  testWidgets('予定を読み込んでいる間も、開いた時点で設定を出しておく', (tester) async {
    app.answerWith(() => Completer<Never>().future);
    await app.pump(tester, settle: false);
    for (var i = 0; i < 10 && find.text('予定').evaluate().isEmpty; i++) {
      await tester.pump();
    }

    expect(find.text('予定'), findsOneWidget);
    expect(find.text('日直のない日'), findsOneWidget);
    expect(find.text('日直をしない日'), findsOneWidget);
  });

  testWidgets('今日から14日分、日付ごとにその日の日直を出す', (tester) async {
    await app.pump(tester, size: const Size(1440, 2000));

    expect(find.text('12/11'), findsOneWidget);
    expect(find.text('12/24'), findsOneWidget);
    expect(find.text('12/25'), findsNothing);
    for (final name in students) {
      expect(find.text(name), findsOneWidget);
    }
  });

  group('日直のない日が続くとき', () {
    const size = Size(1440, 3000);

    testWidgets('折り畳んだ行に、期間と理由を出す', (tester) async {
      app.answer(response(200, longBreak()));
      await app.pump(tester, size: size);

      expect(find.text('12/16 (水) – 1/7 (木)'), findsOneWidget);
      expect(find.text('冬休み'), findsOneWidget);
      expect(find.text('日直なし（冬休み）'), findsNothing);
    });

    testWidgets('理由に名前がなければ、折り畳んだ行にも中の日にも「日直なし」とだけ出す', (tester) async {
      app.answer(response(200, longBreak(name: null)));
      await app.pump(tester, size: size);

      expect(find.text('日直なし'), findsOneWidget);

      await tester.tap(find.text('日直なし'));
      await tester.pumpAndSettle();
      expect(find.text('日直なし'), findsNWidgets(1 + 23));
    });

    // 1/8 は休みの次の日
    double nextDayTop(WidgetTester tester) =>
        tester.getTopLeft(find.text('1/8')).dy;

    testWidgets('折り畳んだ行を開け閉めする間、下の行は元の場所から動いていく', (tester) async {
      app.answer(response(200, longBreak()));
      await app.pump(tester, size: size);
      final closed = nextDayTop(tester);

      await tester.tap(find.text('冬休み'));
      await tester.pump();
      expect(nextDayTop(tester), closed);
      await tester.pump(const Duration(milliseconds: 100));
      final opening = nextDayTop(tester);
      await tester.pumpAndSettle();
      final opened = nextDayTop(tester);
      expect(opening, allOf(greaterThan(closed), lessThan(opened)));

      await tester.tap(find.text('冬休み'));
      await tester.pump();
      expect(nextDayTop(tester), opened);
      await tester.pump(const Duration(milliseconds: 50));
      expect(nextDayTop(tester), allOf(greaterThan(closed), lessThan(opened)));
      await tester.pumpAndSettle();
      expect(nextDayTop(tester), closed);
    });

    testWidgets('動きを減らす設定では、折り畳んだ行をすぐ開く', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      app.answer(response(200, longBreak()));
      await app.pump(tester, size: size);
      final closed = nextDayTop(tester);

      await tester.tap(find.text('冬休み'));
      await tester.pump();
      await tester.pump();
      final opened = nextDayTop(tester);
      expect(opened, greaterThan(closed));

      await tester.pumpAndSettle();
      expect(nextDayTop(tester), opened);
    });

    testWidgets('折り畳んだ行を押すと中の日を出し、もう一度押すと1行に戻す', (tester) async {
      app.answer(response(200, longBreak()));
      await app.pump(tester, size: size);

      await tester.tap(find.text('冬休み'));
      await tester.pumpAndSettle();
      expect(find.text('日直なし（冬休み）'), findsNWidgets(23));

      await tester.tap(find.text('冬休み'));
      await tester.pumpAndSettle();
      expect(find.text('日直なし（冬休み）'), findsNothing);
    });

    testWidgets('途中に日直を追加した日があれば、前後に分かれた行を出す', (tester) async {
      app.answer(response(200, longBreak(breakRows: [19, added, 3])));
      await app.pump(tester, size: size);

      expect(find.text('12/16 (水) – 1/3 (日)'), findsOneWidget);
      expect(find.text('1/4'), findsOneWidget);
      expect(find.text('日直を追加'), findsOneWidget);
      expect(find.text('1/5 (火) – 1/7 (木)'), findsOneWidget);
    });

    testWidgets('開いて中の日に日直を追加しても、残りの日を開いたままにする', (tester) async {
      app.answer(response(200, longBreak()));
      when(
        () => app.mockApi.apiV1GroupsGroupIdDaydutyAdditionsPost(
          groupId: 'g1',
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async {
        app.answer(response(200, longBreak(breakRows: [10, added, 12])));
        return response(201, const DaydutyRecord(id: 'r1'));
      });
      await app.pump(tester, size: size);
      await tester.tap(find.text('冬休み'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('日直なし（冬休み）').at(10));
      await tester.pumpAndSettle();
      await tester.tap(find.text('この日に日直を追加する'));
      await tester.pumpAndSettle();

      final sent = verify(
        () => app.mockApi.apiV1GroupsGroupIdDaydutyAdditionsPost(
          groupId: 'g1',
          body: captureAny(named: 'body'),
        ),
      ).captured.single;
      expect(jsonDecode(jsonEncode(sent)), {'date': '2026-12-26'});
      expect(find.text('12/16 (水) – 12/25 (金)'), findsOneWidget);
      expect(find.text('12/27 (日) – 1/7 (木)'), findsOneWidget);
      expect(find.text('日直なし（冬休み）'), findsNWidgets(22));
    });

    testWidgets('予定を読み直して、閉じた行と開いた行が1つに戻っても、開いた日を開いたままにする', (tester) async {
      app.answer(response(200, longBreak(breakRows: [10, added, 12])));
      await app.pump(tester, size: size);
      await tester.tap(find.text('12/27 (日) – 1/7 (木)'));
      await tester.pumpAndSettle();
      expect(find.text('日直なし（冬休み）'), findsNWidgets(12));

      app.answer(response(200, longBreak()));
      app.container.invalidate(scheduleProvider('g1'));
      for (
        var i = 0;
        i < 10 && find.text('12/16 (水) – 1/7 (木)').evaluate().isEmpty;
        i++
      ) {
        await tester.pump();
      }
      final merged = nextDayTop(tester);
      await tester.pumpAndSettle();

      expect(find.text('日直なし（冬休み）'), findsNWidgets(23));
      expect(merged, nextDayTop(tester));
    });
  });

  testWidgets('日直のない日がいつまで続くか分からなければ、終わりの日を出さない', (tester) async {
    app.answer(
      response(200, longBreak(from: today, breakRows: [367], openEnded: true)),
    );
    await app.pump(tester);

    expect(find.text('12/11 (金) から'), findsOneWidget);
    expect(find.text('冬休み'), findsOneWidget);
  });

  testWidgets('折り畳んだ行を開いてほかのグループへ移ると、そこでは閉じている', (tester) async {
    app
      ..answer(response(200, longBreak()))
      ..answerSameInOtherGroup();
    await app.pump(tester);
    await tester.tap(find.text('冬休み'));
    await tester.pumpAndSettle();

    app.container.read(routerProvider).go('/groups/g2/console/day_duty');
    await tester.pumpAndSettle();

    expect(app.currentLocation, '/groups/g2/console/day_duty');
    expect(find.text('冬休み'), findsOneWidget);
    expect(find.text('日直なし（冬休み）'), findsNothing);
  });

  testWidgets('1日に2人いれば、読点でつないで出す', (tester) async {
    app.answer(response(200, schedule(members: (day) => ['テスト 一郎', 'テスト 二郎'])));
    await app.pump(tester);

    expect(find.text('テスト 一郎、テスト 二郎'), findsWidgets);
  });

  testWidgets('生徒がいなければ、生徒の追加を頼む', (tester) async {
    app
      ..answer(response(200, schedule(members: (_) => [])))
      ..answerStudents([]);
    await app.pump(tester);

    expect(find.text('日直を決めるには、メンバーに生徒を追加してください。'), findsOneWidget);
    expect(find.text('12/11'), findsNothing);
  });

  testWidgets('生徒がいれば、日直のいない日ばかりでも日付を出す', (tester) async {
    app.answer(response(200, schedule(members: (_) => [])));
    await app.pump(tester);

    expect(find.text('日直を決めるには、メンバーに生徒を追加してください。'), findsNothing);
    expect(find.text('12/11'), findsOneWidget);
  });

  testWidgets('読み込めなければ、そう知らせる', (tester) async {
    app.answer(response(500));
    await app.pump(tester);

    expect(
      find.widgetWithText(NoticeText, unexpectedProblemMessage),
      findsOneWidget,
    );
    expect(find.text('12/11'), findsNothing);
  });
}
