import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocsis/components/notice_text.dart';
import 'package:nocsis/components/problem_notice.dart';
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

    testWidgets('6日までは1日ずつ出す', (tester) async {
      app.answer(response(200, longBreak(breakDays: 6)));
      await app.pump(tester, size: size);

      expect(find.text('日直なし'), findsNWidgets(6));
      expect(find.textContaining('日間'), findsNothing);
    });

    testWidgets('7日以上は1行にまとめる', (tester) async {
      app.answer(response(200, longBreak(breakDays: 7)));
      await app.pump(tester, size: size);

      expect(find.text('日直なし（7日間）'), findsOneWidget);
      expect(find.text('〜12/22'), findsOneWidget);
      expect(find.text('日直なし'), findsNothing);
      expect(find.text('12/17'), findsNothing);
    });

    testWidgets('まとめた行を除いて14日分を出す', (tester) async {
      app.answer(response(200, longBreak()));
      await app.pump(tester, size: size);

      // 休みの前の5日と、休み明けの9日
      for (final name in students) {
        expect(find.text(name), findsOneWidget);
      }
      expect(find.text('1/16'), findsOneWidget);
      expect(find.text('1/17'), findsNothing);
    });

    testWidgets('まとめた行を押すと中の日を出し、もう一度押すと1行に戻す', (tester) async {
      app.answer(response(200, longBreak()));
      await app.pump(tester, size: size);

      await tester.tap(find.text('日直なし（23日間）'));
      await tester.pumpAndSettle();
      expect(find.text('日直なし'), findsNWidgets(23));

      await tester.tap(find.text('日直なし（23日間）'));
      await tester.pumpAndSettle();
      expect(find.text('日直なし'), findsNothing);
    });

    testWidgets('途中に日直を追加した日があれば、その日を出し、7日以上続く側だけをまとめる', (tester) async {
      app.answer(response(200, longBreak(dutyOn: {DateTime(2027, 1, 4)})));
      await app.pump(tester, size: size);

      expect(find.text('日直なし（19日間）'), findsOneWidget);
      expect(find.text('〜1/3'), findsOneWidget);
      expect(find.text('1/4'), findsOneWidget);
      expect(find.text('日直を追加'), findsOneWidget);
      expect(find.text('日直なし'), findsNWidgets(3));
    });

    testWidgets('開いて中の日に日直を追加しても、残りの日を開いたままにする', (tester) async {
      app.answer(response(200, longBreak()));
      when(
        () => app.mockApi.apiV1GroupsGroupIdDaydutyAdditionsPost(
          groupId: 'g1',
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async {
        app.answer(response(200, longBreak(dutyOn: {DateTime(2026, 12, 26)})));
        return response(201, const DaydutyRecord(id: 'r1'));
      });
      await app.pump(tester, size: size);
      await tester.tap(find.text('日直なし（23日間）'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('日直なし').at(10));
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
      expect(find.text('日直なし（10日間）'), findsOneWidget);
      expect(find.text('日直なし（12日間）'), findsOneWidget);
      expect(find.text('日直なし'), findsNWidgets(22));
    });
  });

  testWidgets('読み込める範囲の終わりまで日直のない日が続けば、終わりの日を決めつけない', (tester) async {
    app.answer(response(200, longBreak(from: today, breakDays: 200)));
    await app.pump(tester);

    expect(find.text('日直なし（100日以上）'), findsOneWidget);
    expect(find.text('〜'), findsOneWidget);
  });

  testWidgets('まとめた行を開いてほかのグループへ移ると、そこでは閉じている', (tester) async {
    app
      ..answer(response(200, longBreak()))
      ..answerSameInOtherGroup();
    await app.pump(tester);
    await tester.tap(find.text('日直なし（23日間）'));
    await tester.pumpAndSettle();

    app.container.read(routerProvider).go('/groups/g2/console/day_duty');
    await tester.pumpAndSettle();

    expect(app.currentLocation, '/groups/g2/console/day_duty');
    expect(find.text('日直なし（23日間）'), findsOneWidget);
    expect(find.text('日直なし'), findsNothing);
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
