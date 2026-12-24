import 'dart:async';
import 'dart:convert';

import 'package:chopper/chopper.dart' as chopper;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocsis/components/problem_notice.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/routes/router.dart';

import 'test_app.dart';

void main() {
  late DaydutyTestApp app;

  setUpAll(() {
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
    registerFallbackValue(DaydutyAdditionCreateJson(date: DateTime(2000)));
    registerFallbackValue(const DaydutyRuleInput());
  });
  setUp(() => app = DaydutyTestApp());
  tearDown(() => app.dispose());

  Future<void> openDay(
    WidgetTester tester,
    String name, {
    Size size = const Size(412, 2000),
  }) async {
    await app.pump(tester, size: size);
    await tester.tap(find.text(name).first);
    await tester.pumpAndSettle();
  }

  // 送る API。本文は、答えを決めるときは何でも受け、確かめるときは取り出す
  Future<chopper.Response<DaydutyRecord>> skip() =>
      app.mockApi.apiV1GroupsGroupIdDaydutySkipsPost(
        groupId: 'g1',
        body: captureAny(named: 'body'),
      );
  Future<chopper.Response<DaydutyRecord>> swap() =>
      app.mockApi.apiV1GroupsGroupIdDaydutySwapsPost(
        groupId: 'g1',
        body: captureAny(named: 'body'),
      );
  Future<chopper.Response<DaydutyRecord>> add() =>
      app.mockApi.apiV1GroupsGroupIdDaydutyAdditionsPost(
        groupId: 'g1',
        body: captureAny(named: 'body'),
      );

  void answerPost(
    Future<chopper.Response<DaydutyRecord>> Function() post,
    chopper.Response<DaydutyRecord> Function() result, {
    DaydutySchedule? after,
  }) => when(post).thenAnswer((_) async {
    if (after != null) app.answer(response(200, after));
    return result();
  });

  final problemInSheet = find.descendant(
    of: find.byType(BottomSheet),
    matching: find.widgetWithText(ProblemNotice, unexpectedProblemMessage),
  );

  Object? sentBy(Future<chopper.Response<DaydutyRecord>> Function() post) =>
      jsonDecode(jsonEncode(verify(post).captured.single));

  testWidgets('日を押すと、その日の日直と、日直を変える操作を出す', (tester) async {
    await openDay(tester, 'テスト 四郎');

    expect(find.text('12月14日（月）'), findsOneWidget);
    expect(find.text('日直の変更'), findsOneWidget);
    expect(find.text('テスト 四郎を今回だけスキップする'), findsOneWidget);
    expect(find.text('テスト 四郎の日直をしない日に設定する'), findsOneWidget);
    expect(find.text('この日の日直はテスト 五郎になります。'), findsNWidgets(2));
    expect(find.text('テスト 四郎をほかの日の人と入れ替える'), findsOneWidget);
  });

  testWidgets('スキップすると、確認せずに送ってシートを閉じ、SnackBar で取り消せる', (tester) async {
    answerPost(
      skip,
      () => response(201, const DaydutyRecord(id: 'r1')),
      after: skipped(),
    );
    when(
      () => app.mockApi.apiV1GroupsGroupIdDaydutyRecordsRecordIdDelete(
        groupId: 'g1',
        recordId: 'r1',
      ),
    ).thenAnswer((_) async {
      app.answer(response(200, schedule()));
      return response(204);
    });
    await openDay(tester, 'テスト 四郎');

    await tester.tap(find.text('テスト 四郎を今回だけスキップする'));
    await tester.pumpAndSettle();

    expect(sentBy(skip), {'date': '2026-12-14', 'member': 's3'});
    expect(find.text('日直の変更'), findsNothing);
    expect(find.text('テスト 四郎をスキップしました'), findsOneWidget);
    // 帯の2行目に、その日の変更が出る
    expect(find.text('テスト 四郎をスキップ'), findsOneWidget);

    await tester.tap(find.widgetWithText(SnackBarAction, '取り消す'));
    await tester.pumpAndSettle();

    verify(
      () => app.mockApi.apiV1GroupsGroupIdDaydutyRecordsRecordIdDelete(
        groupId: 'g1',
        recordId: 'r1',
      ),
    ).called(1);
    expect(find.text('テスト 四郎をスキップ'), findsNothing);
  });

  testWidgets('SnackBar で取り消せなければ、日直の画面の見出しの直下に知らせる', (tester) async {
    answerPost(
      skip,
      () => response(201, const DaydutyRecord(id: 'r1')),
      after: skipped(),
    );
    when(
      () => app.mockApi.apiV1GroupsGroupIdDaydutyRecordsRecordIdDelete(
        groupId: 'g1',
        recordId: 'r1',
      ),
    ).thenAnswer((_) async => response(500));
    await openDay(tester, 'テスト 四郎');
    await tester.tap(find.text('テスト 四郎を今回だけスキップする'));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(SnackBarAction, '取り消す'));
    await tester.pumpAndSettle();

    expect(
      find.widgetWithText(ProblemNotice, unexpectedProblemMessage),
      findsOneWidget,
    );
    expect(find.text('テスト 四郎をスキップ'), findsOneWidget);
  });

  testWidgets('ほかの画面で SnackBar から取り消せなければ、日直の画面に戻ったときに知らせ、離れたら消す', (
    tester,
  ) async {
    answerPost(
      skip,
      () => response(201, const DaydutyRecord(id: 'r1')),
      after: skipped(),
    );
    final undone = Completer<chopper.Response<dynamic>>();
    when(
      () => app.mockApi.apiV1GroupsGroupIdDaydutyRecordsRecordIdDelete(
        groupId: 'g1',
        recordId: 'r1',
      ),
    ).thenAnswer((_) => undone.future);
    await openDay(tester, 'テスト 四郎');
    await tester.tap(find.text('テスト 四郎を今回だけスキップする'));
    await tester.pumpAndSettle();
    final router = app.container.read(routerProvider);

    await tester.tap(find.widgetWithText(SnackBarAction, '取り消す'));
    router.go('/groups/g1/console/member');
    await tester.pumpAndSettle();
    undone.complete(response(500));
    await tester.pumpAndSettle();
    final problem = find.widgetWithText(
      ProblemNotice,
      unexpectedProblemMessage,
    );
    expect(problem, findsNothing);

    router.go(location);
    await tester.pumpAndSettle();
    expect(problem, findsOneWidget);

    router.go('/groups/g1/console/member');
    await tester.pumpAndSettle();
    router.go(location);
    await tester.pumpAndSettle();
    expect(problem, findsNothing);
  });

  testWidgets('返事が途切れても、予定を読み直して今の日直を出す', (tester) async {
    when(skip).thenAnswer((_) async {
      app.answer(response(200, skipped()));
      throw http.ClientException('途切れた');
    });
    await openDay(tester, 'テスト 四郎');

    await tester.tap(find.text('テスト 四郎を今回だけスキップする'));
    await tester.pumpAndSettle();

    expect(find.byType(ProblemNotice), findsOneWidget);
    expect(find.text('テスト 五郎に変更'), findsOneWidget);
  });

  testWidgets('送っている間に決まりの行を押しても、その決まりを開かない', (tester) async {
    app.answer(response(200, changed()));
    final sent = Completer<chopper.Response<DaydutyRecord>>();
    when(skip).thenAnswer((_) => sent.future);
    await openDay(tester, 'テスト 二郎');

    await tester.tap(find.text('テスト 二郎を今回だけスキップする'));
    await tester.pump();
    await tester.tap(find.text('テスト 三郎の日直をしない日（部活の大会）'));
    sent.complete(response(500));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();

    expect(find.text('日直の変更'), findsNothing);
    expect(app.currentLocation, location);
  });

  testWidgets('送れなければ、シートの見出しの直下に知らせて留まる', (tester) async {
    answerPost(skip, () => response(500));
    await openDay(tester, 'テスト 四郎');

    await tester.tap(find.text('テスト 四郎を今回だけスキップする'));
    await tester.pumpAndSettle();

    expect(
      find.widgetWithText(ProblemNotice, unexpectedProblemMessage),
      findsOneWidget,
    );
    expect(find.text('日直の変更'), findsOneWidget);
  });

  testWidgets('日直をしない日に設定できなければ、シートの見出しの直下に知らせて留まる', (tester) async {
    when(
      () => app.mockApi.apiV1GroupsGroupIdDaydutyRulesPost(
        groupId: 'g1',
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async => response(500));
    await openDay(tester, 'テスト 四郎');

    await tester.tap(find.text('テスト 四郎の日直をしない日に設定する'));
    await tester.pumpAndSettle();

    expect(problemInSheet, findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('日直を追加できなければ、シートの見出しの直下に知らせて留まる', (tester) async {
    app.answer(response(200, changed()));
    answerPost(add, () => response(500));
    await openDay(tester, '日直なし（週末）');

    await tester.tap(find.text('この日に日直を追加する'));
    await tester.pumpAndSettle();

    expect(problemInSheet, findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('行の「取り消す」で戻せなければ、シートの見出しの直下に知らせ、変更の行を残す', (tester) async {
    app.answer(response(200, skipped()));
    when(
      () => app.mockApi.apiV1GroupsGroupIdDaydutyRecordsRecordIdDelete(
        groupId: 'g1',
        recordId: 'r1',
      ),
    ).thenAnswer((_) async => response(500));
    await openDay(tester, 'テスト 五郎');

    await tester.tap(find.widgetWithText(TextButton, '取り消す'));
    await tester.pumpAndSettle();

    expect(problemInSheet, findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('テスト 四郎をスキップ'),
      ),
      findsOneWidget,
    );
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('変える操作が1つもない日は、操作の見出しを出さない', (tester) async {
    final before = schedule();
    app.answer(
      response(
        200,
        before.withDays([
          before.days.first.copyWith(
            members: const [],
            events: changed().days.first.events.skip(2).toList(),
          ),
          ...before.days.skip(1),
        ]),
      ),
    );
    await openDay(tester, '日直なし');

    expect(find.text('テスト 三郎の日直をしない日（部活の大会）'), findsOneWidget);
    expect(find.text('日直の変更'), findsNothing);
  });

  testWidgets('変えられない日は押せない', (tester) async {
    final before = schedule();
    app.answer(
      response(
        200,
        before.withDays([
          before.days.first.copyWith(editable: false),
          ...before.days.skip(1),
        ]),
      ),
    );
    await openDay(tester, 'テスト 一郎');

    expect(find.text('日直の変更'), findsNothing);
  });

  testWidgets('ほかにいなければ、日直をしない日にしたときの日直は出さない', (tester) async {
    final before = schedule();
    app.answer(
      response(
        200,
        before.withDays([
          before.days.first.copyWith(
            members: [
              // 1人だけなら、スキップしても同じ人の次の番が務め、日直をしない日にすると誰もいない
              DaydutySchedule$Rows$Item$Days$Item$Members$Item(
                id: 's0',
                name: 'テスト 一郎',
                ifSkipped:
                    const DaydutySchedule$Rows$Item$Days$Item$Members$Item$IfSkipped(
                      id: 's0',
                      name: 'テスト 一郎',
                    ),
              ),
            ],
          ),
          ...before.days.skip(1),
        ]),
      ),
    );
    await openDay(tester, 'テスト 一郎');

    expect(find.text('この日の日直はテスト 一郎になります。'), findsOneWidget);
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
    // 取り消せるのは先生が加えた変更だけ
    expect(find.widgetWithText(TextButton, '取り消す'), findsNWidgets(2));
  });

  testWidgets('行の「取り消す」で、加えた変更を戻す', (tester) async {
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

    await tester.tap(find.widgetWithText(TextButton, '取り消す'));
    await tester.pumpAndSettle();

    expect(find.text('スキップを取り消しました'), findsOneWidget);
    expect(find.text('テスト 四郎をスキップ'), findsNothing);
  });

  testWidgets('日直をしない日に設定すると、その日だけの決まりを足し、SnackBar で消せる', (tester) async {
    when(
      () => app.mockApi.apiV1GroupsGroupIdDaydutyRulesPost(
        groupId: 'g1',
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async => response(201, const DaydutyRule(id: 'x9')));
    when(
      () => app.mockApi.apiV1GroupsGroupIdDaydutyRulesRuleIdDelete(
        groupId: 'g1',
        ruleId: 'x9',
      ),
    ).thenAnswer((_) async => response(204));
    await openDay(tester, 'テスト 四郎');

    await tester.tap(find.text('テスト 四郎の日直をしない日に設定する'));
    await tester.pumpAndSettle();

    final sent =
        verify(
              () => app.mockApi.apiV1GroupsGroupIdDaydutyRulesPost(
                groupId: 'g1',
                body: captureAny(named: 'body'),
              ),
            ).captured.single
            as DaydutyRuleInput;
    expect(sent.toJson(), {
      'member': 's3',
      'start': {'date': '2026-12-14'},
      'end': {'date': '2026-12-15'},
    });
    expect(find.text('日直をしない日に設定しました'), findsOneWidget);

    await tester.tap(find.widgetWithText(SnackBarAction, '取り消す'));
    await tester.pumpAndSettle();

    verify(
      () => app.mockApi.apiV1GroupsGroupIdDaydutyRulesRuleIdDelete(
        groupId: 'g1',
        ruleId: 'x9',
      ),
    ).called(1);
  });

  testWidgets('日直のない日を押すと、決まりと、日直を追加する操作を出す', (tester) async {
    app.answer(response(200, changed()));
    answerPost(add, () => response(201, const DaydutyRecord(id: 'r9')));
    await openDay(tester, '日直なし（週末）');

    expect(find.text('日直のない日（週末）'), findsOneWidget);
    expect(find.text('この日の日直はテスト 二郎になります。'), findsOneWidget);

    await tester.tap(find.text('この日に日直を追加する'));
    await tester.pumpAndSettle();

    expect(sentBy(add), {'date': '2026-12-12'});
    expect(find.text('日直を追加しました'), findsOneWidget);
  });

  testWidgets('シートを開いている間に、折り畳んだ行がなくなっても、入れ替えを開ける', (tester) async {
    app.answer(response(200, longBreak(breakRows: [3])));
    // ほかの先生が先に追加していて、残りの日直のない日が1日ずつに分かれる
    when(add).thenAnswer((_) async {
      app.answer(response(200, longBreak(breakRows: [1, added, 1])));
      return response(409);
    });
    await openDay(tester, '冬休み');
    await tester.tap(find.text('日直なし（冬休み）').at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.text('この日に日直を追加する'));
    await tester.pumpAndSettle();

    await tester.tap(find.textContaining('をほかの日の人と入れ替える'));
    await tester.pumpAndSettle();

    expect(app.currentLocation, '$location/2026-12-17/swap');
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
    await openDay(tester, '日直なし（週末）');

    await tester.tap(find.text('日直のない日（週末）'));
    await tester.pumpAndSettle();

    expect(app.currentLocation, '$location/no_duty_days/n1/edit');
  });

  for (final (name, day, row, title) in [
    ('入れ替え', 'テスト 四郎', 'テスト 四郎をほかの日の人と入れ替える', '順番の入れ替え'),
    ('日直をしない日', 'テスト 二郎', 'テスト 三郎の日直をしない日（部活の大会）', '日直をしない日の変更'),
    ('日直のない日', '日直なし（週末）', '日直のない日（週末）', '日直のない日の変更'),
  ]) {
    testWidgets('$nameへ移る間、開いた画面が閉じていくシートの上に重なる', (tester) async {
      if (name != '入れ替え') app.answer(response(200, changed()));
      await openDay(tester, day);
      await tester.tap(find.text(row));
      final sheet = find.byType(BottomSheet);
      final page = find.text(title);
      while (page.evaluate().isEmpty) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      await tester.pump(const Duration(milliseconds: 10));

      // Overlay は後ろに並ぶものほど上に描く
      final painted = tester.allElements.toList();
      expect(sheet, findsOneWidget);
      expect(
        painted.indexOf(tester.element(page)),
        greaterThan(painted.indexOf(tester.element(sheet))),
      );
      await tester.pumpAndSettle();
    });
  }

  group('入れ替え', () {
    Future<void> openSwap(WidgetTester tester, Size size) async {
      await openDay(tester, 'テスト 四郎', size: size);
      await tester.tap(find.text('テスト 四郎をほかの日の人と入れ替える'));
      await tester.pumpAndSettle();
    }

    testWidgets('シートを閉じて、相手を選ぶダイアログを URL で開く', (tester) async {
      await openSwap(tester, const Size(1440, 2000));

      expect(app.currentLocation, '$location/2026-12-14/swap');
      expect(find.text('日直の変更'), findsNothing);
      expect(find.text('12月14日（月）のテスト 四郎と順番を入れ替える人を選択してください。'), findsOneWidget);
    });

    testWidgets('パソコンでは、選ぶまで確定を押せない', (tester) async {
      answerPost(swap, () => response(201, const DaydutyRecord(id: 'r5')));
      await openSwap(tester, const Size(1440, 2000));

      TextButton confirm() =>
          tester.widget(find.widgetWithText(TextButton, '入れ替える'));
      expect(confirm().onPressed, isNull);

      await tester.tap(
        find.descendant(
          of: find.byType(RadioGroup<DateTime>),
          matching: find.text('テスト 六郎'),
        ),
      );
      await tester.pumpAndSettle();
      expect(confirm().onPressed, isNotNull);
      await tester.tap(find.widgetWithText(TextButton, '入れ替える'));
      await tester.pumpAndSettle();

      expect(sentBy(swap), {
        'date': '2026-12-14',
        'member': 's3',
        'partner': {'date': '2026-12-16', 'member': 's5'},
      });
      expect(app.currentLocation, location);
      expect(find.text('テスト 四郎とテスト 六郎の順番を入れ替えました'), findsOneWidget);
    });

    testWidgets('入れ替えた後、SnackBar で取り消せる', (tester) async {
      answerPost(swap, () => response(201, const DaydutyRecord(id: 'r5')));
      Future<chopper.Response<dynamic>> undo() =>
          app.mockApi.apiV1GroupsGroupIdDaydutyRecordsRecordIdDelete(
            groupId: 'g1',
            recordId: 'r5',
          );
      when(undo).thenAnswer((_) async => response(204));
      await openSwap(tester, const Size(1440, 2000));
      await tester.tap(
        find.descendant(
          of: find.byType(RadioGroup<DateTime>),
          matching: find.text('テスト 六郎'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, '入れ替える'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(SnackBarAction, '取り消す'));
      await tester.pumpAndSettle();

      verify(undo).called(1);
    });

    testWidgets('同じ人が務めるほかの日は選べない', (tester) async {
      // 3人で回すと、12/14 の テスト 一郎 は 12/17 にも務める
      final before = schedule();
      app.answer(
        response(
          200,
          before.withDays([
            for (final (i, day) in before.days.indexed)
              day.copyWith(members: before.days[i % 3].members),
          ]),
        ),
      );
      await app.pump(
        tester,
        size: const Size(1440, 2000),
        path: '$location/2026-12-14/swap',
      );

      Finder radios(String name) => find.descendant(
        of: find.ancestor(
          of: find.descendant(
            of: find.byType(RadioGroup<DateTime>),
            matching: find.text(name),
          ),
          matching: find.byType(InkWell),
        ),
        matching: find.byType(Radio<DateTime>),
      );
      expect(radios('テスト 一郎'), findsNothing);
      expect(radios('テスト 二郎'), findsWidgets);
    });

    testWidgets('スマホでは、選ばずに確定を押すと選ぶ所のそばに知らせる', (tester) async {
      await openSwap(tester, const Size(412, 2000));

      expect(find.byType(Dialog), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, '入れ替える'));
      await tester.pumpAndSettle();

      expect(find.text('入れ替える人を選択してください。'), findsOneWidget);
    });

    testWidgets('日直をしない日に当たるなら、下まで送っていても見える所に、ほかの人を選ぶよう知らせる', (tester) async {
      answerPost(swap, () => response(422));
      await app.pump(
        tester,
        size: const Size(1440, 768),
        path: '$location/2026-12-14/swap',
      );

      final last = find.byType(Radio<DateTime>).last;
      await tester.ensureVisible(last);
      await tester.pumpAndSettle();
      await tester.tap(last);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, '入れ替える'));
      await tester.pumpAndSettle();

      expect(
        find.text('入れ替えると、日直をしない日に当たる人がいます。ほかの人を選択してください。').hitTestable(),
        findsOneWidget,
      );
      expect(app.currentLocation, '$location/2026-12-14/swap');
    });

    testWidgets('ほかの理由で入れ替えられなければ、ダイアログの見出しの直下に知らせて留まる', (tester) async {
      answerPost(swap, () => response(409));
      await openSwap(tester, const Size(1440, 2000));

      await tester.tap(
        find.descendant(
          of: find.byType(RadioGroup<DateTime>),
          matching: find.text('テスト 六郎'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, '入れ替える'));
      await tester.pumpAndSettle();

      expect(
        find.widgetWithText(ProblemNotice, unexpectedProblemMessage),
        findsOneWidget,
      );
      expect(app.currentLocation, '$location/2026-12-14/swap');
    });

    // 相手を選んで送り、返事を待つ間にダイアログを閉じようとする
    Future<Completer<chopper.Response<DaydutyRecord>>> closeWhileSending(
      WidgetTester tester,
    ) async {
      final sent = Completer<chopper.Response<DaydutyRecord>>();
      when(swap).thenAnswer((_) => sent.future);
      await openSwap(tester, const Size(1440, 2000));
      await tester.tap(
        find.descendant(
          of: find.byType(RadioGroup<DateTime>),
          matching: find.text('テスト 六郎'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, '入れ替える'));
      await tester.pump();
      await tester.tap(find.widgetWithText(TextButton, 'キャンセル'));
      await tester.pumpAndSettle();
      expect(find.text('順番の入れ替え'), findsOneWidget);
      return sent;
    }

    testWidgets('返事を待つ間にキャンセルを押したら、入れ替えられてから閉じ、取り消せる', (tester) async {
      final sent = await closeWhileSending(tester);

      sent.complete(response(201, const DaydutyRecord(id: 'r5')));
      await tester.pumpAndSettle();

      expect(find.text('順番の入れ替え'), findsNothing);
      expect(app.currentLocation, location);
      expect(find.widgetWithText(SnackBarAction, '取り消す'), findsOneWidget);
      verify(swap).called(1);
    });

    testWidgets('返事を待つ間にキャンセルを押しても、入れ替えられなければ閉じずに知らせる', (tester) async {
      final sent = await closeWhileSending(tester);

      sent.complete(response(500));
      await tester.pumpAndSettle();

      expect(find.text('順番の入れ替え'), findsOneWidget);
      expect(
        find.widgetWithText(ProblemNotice, unexpectedProblemMessage),
        findsOneWidget,
      );
    });

    testWidgets('日付でない URL を開くと、問題が起きたと出す', (tester) async {
      await app.pump(tester, path: '$location/2026-13-40/swap');

      expect(find.text('順番の入れ替え'), findsOneWidget);
      expect(find.text(unexpectedProblemMessage), findsOneWidget);
    });
  });
}
