import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocsis/components/problem_notice.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';

import 'test_app.dart';

void main() {
  late DaydutyTestApp app;

  setUpAll(() {
    registerFallbackValue(
      DaydutySkipCreateJson(date: DateTime(2000), member: ''),
    );
  });
  setUp(() => app = DaydutyTestApp());
  tearDown(() => app.dispose());

  Future<void> openDay(WidgetTester tester, String name) async {
    await app.pump(tester, size: const Size(412, 2000));
    await tester.tap(find.text(name).first);
    await tester.pumpAndSettle();
  }

  testWidgets('日を押すと、その日の日直と、飛ばしたときの次の番の日を出す', (tester) async {
    await openDay(tester, 'テスト 四郎');

    expect(find.text('12月14日（月）'), findsOneWidget);
    expect(find.text('今回の番を飛ばす'), findsOneWidget);
    expect(find.text('テスト 四郎 の次の番は 12月27日 になります'), findsOneWidget);
  });

  testWidgets('飛ばすと、シートを開いたまま新しい日直と変更を出す', (tester) async {
    when(
      () => app.mockApi.apiV1GroupsGroupIdDaydutySkipsPost(
        groupId: 'g1',
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async {
      app.answer(response(200, skipped()));
      return response(201, const DaydutyRecord(id: 'r1'));
    });
    await openDay(tester, 'テスト 四郎');

    await tester.tap(find.text('今回の番を飛ばす'));
    await tester.pumpAndSettle();
    expect(find.text('テスト 四郎 の今回の番を飛ばします。次の番は 12月27日 です。'), findsOneWidget);
    await tester.tap(find.text('飛ばす'));
    await tester.pumpAndSettle();

    final sent =
        verify(
              () => app.mockApi.apiV1GroupsGroupIdDaydutySkipsPost(
                groupId: 'g1',
                body: captureAny(named: 'body'),
              ),
            ).captured.single
            as DaydutySkipCreateJson;
    expect(sent.toJson(), {'date': '2026-12-14', 'member': 's3'});
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('テスト 五郎に変更'), findsOneWidget);
    expect(find.text('テスト 四郎 から変更しました'), findsOneWidget);
  });

  testWidgets('飛ばせなければ、ダイアログの見出しの直下に知らせて留まる', (tester) async {
    when(
      () => app.mockApi.apiV1GroupsGroupIdDaydutySkipsPost(
        groupId: 'g1',
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async => response(409));
    await openDay(tester, 'テスト 四郎');

    await tester.tap(find.text('今回の番を飛ばす'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('飛ばす'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(
      find.widgetWithText(ProblemNotice, unexpectedProblemMessage),
      findsOneWidget,
    );
    // 開いた後に日直が変わっていたので、同じ中身では送り直せない
    expect(
      tester
          .widget<TextButton>(find.widgetWithText(TextButton, '飛ばす'))
          .onPressed,
      isNull,
    );
  });

  testWidgets('通信などで飛ばせなければ、もう一度押せる', (tester) async {
    when(
      () => app.mockApi.apiV1GroupsGroupIdDaydutySkipsPost(
        groupId: 'g1',
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async => response(500));
    await openDay(tester, 'テスト 四郎');

    await tester.tap(find.text('今回の番を飛ばす'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('飛ばす'));
    await tester.pumpAndSettle();

    expect(
      find.widgetWithText(ProblemNotice, unexpectedProblemMessage),
      findsOneWidget,
    );
    expect(
      tester
          .widget<TextButton>(find.widgetWithText(TextButton, '飛ばす'))
          .onPressed,
      isNotNull,
    );
  });

  testWidgets('変えられない日は押せない', (tester) async {
    final before = schedule();
    app.answer(
      response(
        200,
        before.copyWith(
          days: [
            before.days.first.copyWith(editable: false),
            ...before.days.skip(1),
          ],
        ),
      ),
    );
    await openDay(tester, 'テスト 一郎');

    expect(find.text('今回の番を飛ばす'), findsNothing);
  });

  testWidgets('変更を取り消すと、元の日直に戻す', (tester) async {
    app.answer(response(200, skipped()));
    when(
      () => app.mockApi.apiV1GroupsGroupIdDaydutyRecordsRecordIdDelete(
        groupId: 'g1',
        recordId: 'r1',
      ),
    ).thenAnswer((_) async {
      app.answer(response(200, schedule()));
      return response(204);
    });
    await openDay(tester, 'テスト 五郎');

    await tester.tap(find.text('取り消す'));
    await tester.pumpAndSettle();
    expect(find.text('12月14日の日直を テスト 四郎 に戻します。'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, '取り消す').last);
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('テスト 五郎に変更'), findsNothing);
    expect(find.text('テスト 四郎 から変更しました'), findsNothing);
  });

  testWidgets('変更が重なった日は、起きたことを番が来た順に並べ、それぞれ誰に変わったかを出す', (tester) async {
    app.answer(response(200, changed()));
    await app.pump(tester, size: const Size(412, 2000));

    expect(find.text('テスト 一郎をスキップ、ほか2件'), findsOneWidget);

    await tester.tap(find.text('テスト 二郎').first);
    await tester.pumpAndSettle();

    final rows = [
      'テスト 一郎をスキップ',
      'テスト 二郎とテスト 三郎の順番を入れ替え',
      'テスト 三郎の日直をしない日（部活の大会）',
    ];
    final tops = [for (final row in rows) tester.getTopLeft(find.text(row)).dy];
    expect(tops, orderedEquals([...tops]..sort()));
    expect(find.text('テスト 二郎に変更'), findsNWidgets(2));
    expect(find.text('テスト 三郎に変更'), findsOneWidget);
  });

  testWidgets('日直をしない日の行を押すと、シートを閉じてその決まりを開く', (tester) async {
    app.answer(response(200, changed()));
    await openDay(tester, 'テスト 二郎');

    await tester.tap(find.text('テスト 三郎の日直をしない日（部活の大会）'));
    await tester.pumpAndSettle();

    expect(app.currentLocation, '$location/exclusions/x1/edit');
    expect(find.text('12月11日（金）'), findsNothing);
  });

  testWidgets('日直のない日の行を押すと、シートを閉じてその決まりを開く', (tester) async {
    app.answer(response(200, changed()));
    await openDay(tester, '日直なし');

    await tester.tap(find.text('日直のない日（週末）'));
    await tester.pumpAndSettle();

    expect(app.currentLocation, '$location/no_duty_days/n1/edit');
  });
}
