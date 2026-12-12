import 'dart:async';
import 'dart:convert';

import 'package:chopper/chopper.dart' as chopper;
import 'package:http/http.dart' as http;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocsis/components/notice_text.dart';
import 'package:nocsis/components/problem_notice.dart';
import 'package:nocsis/generated/api_client/api.enums.swagger.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';

import 'package:nocsis/routes/router.dart';

import '../../../../helpers/fake_backend.dart';
import '../test_app.dart';

void main() {
  late CalendarTestApp app;

  setUpAll(() {
    registerFallbackValue(const GroupCalendarPutJson(calendarId: ''));
    registerFallbackValue(ApiV1GroupsGroupIdCalendarsKindPutKind.events);
  });

  setUp(() => app = CalendarTestApp());
  tearDown(() => app.dispose());

  void answerSave(int status) =>
      when(
        () => app.mockApi.apiV1GroupsGroupIdCalendarsKindPut(
          groupId: 'g1',
          kind: any(named: 'kind'),
          body: any(named: 'body'),
        ),
      ).thenAnswer((invocation) async {
        final calendarId =
            (invocation.namedArguments[#body] as GroupCalendarPutJson)
                .calendarId;
        return switch (status) {
          400 => unshared(calendarId),
          _ => response(status),
        };
      });

  FilledButton save(WidgetTester tester) =>
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, '保存'));

  testWidgets('共有先のサービスアカウントと、今の ID を出す', (tester) async {
    await app.pump(tester, '/groups/g1/console/calendar/events');

    expect(find.text('イベントのカレンダー'), findsOneWidget);
    expect(find.text(readerEmail), findsOneWidget);
    expect(
      find.widgetWithText(TextField, 'events@group.calendar.google.com'),
      findsOneWidget,
    );
  });

  testWidgets('サービスアカウントをコピーできる', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    await app.pump(tester, '/groups/g1/console/calendar/events');

    await tester.tap(find.byTooltip('サービスアカウントをコピー'));
    await tester.pump();

    expect(copied, readerEmail);
    expect(find.text('サービスアカウントをコピーしました'), findsOneWidget);
  });

  testWidgets('ID を変えるまでは保存できない', (tester) async {
    await app.pump(tester, '/groups/g1/console/calendar/events');
    expect(save(tester).onPressed, isNull);

    await tester.enterText(find.byType(TextField), 'new@example.com');
    await tester.pump();
    expect(save(tester).onPressed, isNotNull);

    await tester.enterText(find.byType(TextField), '  ');
    await tester.pump();
    expect(save(tester).onPressed, isNull);
  });

  testWidgets('保存すると、前後の空白を除いた ID をその種類で送り、一覧へ戻る', (tester) async {
    Object? sentJson;
    String? sentPath;
    // 送る JSON は生成コードが作るので、本物のクライアントを通して確かめる
    final backend = fakeBackend(
      {
        '/api/v1/groups/g1/calendars/events': const GroupCalendar(
          calendarId: 'new@example.com',
          readable: true,
        ).toJson(),
      },
      onRequest: (request) {
        sentPath = request.url.path;
        sentJson = jsonDecode(request.body);
      },
    );
    when(
      () => app.mockApi.apiV1GroupsGroupIdCalendarsKindPut(
        groupId: 'g1',
        kind: any(named: 'kind'),
        body: any(named: 'body'),
      ),
    ).thenAnswer(
      (invocation) => backend
          .apiV1GroupsGroupIdCalendarsKindPut(
            groupId: 'g1',
            kind:
                invocation.namedArguments[#kind]
                    as ApiV1GroupsGroupIdCalendarsKindPutKind,
            body: invocation.namedArguments[#body] as GroupCalendarPutJson,
          )
          .whenComplete(
            () => app.answerCalendars(
              groupCalendars().copyWith(
                events: const GroupCalendar(
                  calendarId: 'new@example.com',
                  readable: true,
                ),
              ),
            ),
          ),
    );
    await app.pump(tester, '/groups/g1/console/calendar');
    await tester.tap(find.widgetWithText(TextButton, '変更する').last);
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), ' new@example.com ');
    await tester.pump();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(sentPath, '/api/v1/groups/g1/calendars/events');
    expect(sentJson, {'calendarId': 'new@example.com'});
    expect(app.location, '/groups/g1/console/calendar');
    // 一覧は保存したあとの値を取り直す
    verify(() => app.mockApi.apiV1GroupsGroupIdCalendarsGet(groupId: 'g1'))
        .called(greaterThan(1));
  });

  testWidgets('共有されていないカレンダーは保存されず、欄にそう出す', (tester) async {
    answerSave(400);
    await app.pump(tester, '/groups/g1/console/calendar/events');

    await tester.enterText(find.byType(TextField), 'other@example.com');
    await tester.pump();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(app.location, '/groups/g1/console/calendar/events');
    expect(find.text('サービスアカウントに共有されていません。'), findsOneWidget);

    // 直し始めたら、前のエラーは消す
    await tester.enterText(find.byType(TextField), 'other2@example.com');
    await tester.pump();
    expect(find.text('サービスアカウントに共有されていません。'), findsNothing);
  });

  testWidgets('ほかの理由で保存できないときは、見出しの直下に知らせる', (tester) async {
    answerSave(500);
    await app.pump(tester, '/groups/g1/console/calendar/events');

    await tester.enterText(find.byType(TextField), 'other@example.com');
    await tester.pump();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(find.text(unexpectedProblemMessage), findsOneWidget);
  });

  testWidgets('URL で開いても、← で一覧へ戻る', (tester) async {
    await app.pump(tester, '/groups/g1/console/calendar/classes');
    expect(find.text('授業のカレンダー'), findsOneWidget);

    await tester.tap(find.byTooltip('戻る'));
    await tester.pumpAndSettle();

    expect(app.location, '/groups/g1/console/calendar');
  });

  testWidgets('授業とイベントのほかの種類は、開かない', (tester) async {
    await app.pump(tester, '/groups/g1/console/calendar/holidays');

    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('ID の形の検証ではじかれたときは、共有のせいにしない', (tester) async {
    when(
      () => app.mockApi.apiV1GroupsGroupIdCalendarsKindPut(
        groupId: 'g1',
        kind: any(named: 'kind'),
        body: any(named: 'body'),
      ),
    ).thenAnswer(
      (_) async => chopper.Response(
        http.Response('{"success":false,"error":[]}', 400),
        null,
      ),
    );
    await app.pump(tester, '/groups/g1/console/calendar/events');

    await tester.enterText(find.byType(TextField), 'other@example.com');
    await tester.pump();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(find.text(unexpectedProblemMessage), findsOneWidget);
    expect(find.text('サービスアカウントに共有されていません。'), findsNothing);
  });

  testWidgets('保存の返事を待つ間に戻っても、共有されていなければ画面に留まって入力欄に出し、もう一度戻れる', (tester) async {
    final saved = Completer<chopper.Response<GroupCalendar>>();
    when(
      () => app.mockApi.apiV1GroupsGroupIdCalendarsKindPut(
        groupId: 'g1',
        kind: any(named: 'kind'),
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) => saved.future);
    await app.pump(tester, '/groups/g1/console/calendar');
    await tester.tap(find.widgetWithText(TextButton, '変更する').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'other@example.com');
    await tester.pump();
    await tester.tap(find.text('保存'));
    await tester.pump();

    await tester.tap(find.byTooltip('戻る'));
    await tester.pumpAndSettle();
    saved.complete(unshared('other@example.com'));
    await tester.pumpAndSettle();

    expect(app.location, '/groups/g1/console/calendar/events');
    expect(find.text('サービスアカウントに共有されていません。'), findsOneWidget);

    await tester.tap(find.byTooltip('戻る'));
    await tester.pumpAndSettle();
    expect(app.location, '/groups/g1/console/calendar');
  });

  testWidgets('保存の返事を待つ間に戻っても、保存できれば一覧に新しい ID を出す', (tester) async {
    final saved = Completer<chopper.Response<GroupCalendar>>();
    when(
      () => app.mockApi.apiV1GroupsGroupIdCalendarsKindPut(
        groupId: 'g1',
        kind: any(named: 'kind'),
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) => saved.future);
    await app.pump(tester, '/groups/g1/console/calendar');
    await tester.tap(find.widgetWithText(TextButton, '変更する').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'new@example.com');
    await tester.pump();
    await tester.tap(find.text('保存'));
    await tester.pump();

    await tester.tap(find.byTooltip('戻る'));
    await tester.pumpAndSettle();
    app.answerCalendars(
      groupCalendars().copyWith(
        events: const GroupCalendar(
          calendarId: 'new@example.com',
          readable: true,
        ),
      ),
    );
    saved.complete(
      response(
        200,
        const GroupCalendar(calendarId: 'new@example.com', readable: true),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('new@example.com'), findsOneWidget);
  });

  testWidgets('保存の返事を待つ間にブラウザで戻ったら、保存できてから一覧へ1つだけ戻る', (tester) async {
    final saved = Completer<chopper.Response<GroupCalendar>>();
    when(
      () => app.mockApi.apiV1GroupsGroupIdCalendarsKindPut(
        groupId: 'g1',
        kind: any(named: 'kind'),
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) => saved.future);
    await app.pump(tester, '/groups/g1/console/calendar');
    await tester.tap(find.widgetWithText(TextButton, '変更する').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'new@example.com');
    await tester.pump();
    await tester.tap(find.text('保存'));
    await tester.pump();

    unawaited(
      app.container
          .read(routerProvider)
          .routeInformationProvider
          .didPushRouteInformation(
            RouteInformation(uri: Uri.parse('/groups/g1/console/calendar')),
          ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);

    app.answerCalendars(
      groupCalendars().copyWith(
        events: const GroupCalendar(
          calendarId: 'new@example.com',
          readable: true,
        ),
      ),
    );
    saved.complete(
      response(
        200,
        const GroupCalendar(calendarId: 'new@example.com', readable: true),
      ),
    );
    await tester.pumpAndSettle();

    expect(app.location, '/groups/g1/console/calendar');
    expect(find.byType(TextField), findsNothing);
    expect(find.text('new@example.com'), findsOneWidget);
  });

  testWidgets('カレンダーの設定を読み込めなければ、そう出す', (tester) async {
    when(() => app.mockApi.apiV1GroupsGroupIdCalendarsGet(groupId: 'g1'))
        .thenAnswer((_) async => response(500));
    await app.pump(tester, '/groups/g1/console/calendar/events');

    expect(
      find.widgetWithText(NoticeText, unexpectedProblemMessage),
      findsOneWidget,
    );
    expect(find.byType(TextField), findsNothing);
  });
}
