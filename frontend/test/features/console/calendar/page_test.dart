import 'dart:async';

import 'package:chopper/chopper.dart' as chopper;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';

import 'test_app.dart';

void main() {
  late CalendarTestApp app;

  setUp(() => app = CalendarTestApp());
  tearDown(() => app.dispose());

  testWidgets('授業とイベントのカレンダーを、それぞれの ID と並べる', (tester) async {
    await app.pump(tester, '/groups/g1/console/calendar');

    expect(find.text('授業のカレンダー'), findsOneWidget);
    expect(find.text('classes@group.calendar.google.com'), findsOneWidget);
    expect(find.text('イベントのカレンダー'), findsOneWidget);
    expect(find.text('events@group.calendar.google.com'), findsOneWidget);
    expect(find.text('サービスアカウントに共有されていません'), findsNothing);
  });

  testWidgets('読めないカレンダーは、ID の代わりに共有されていないことを出す', (tester) async {
    app.answerCalendars(groupCalendars(eventsReadable: false));
    await app.pump(tester, '/groups/g1/console/calendar');

    expect(find.text('classes@group.calendar.google.com'), findsOneWidget);
    expect(find.text('events@group.calendar.google.com'), findsNothing);
    expect(find.text('サービスアカウントに共有されていません'), findsOneWidget);
  });

  testWidgets('確かめている間は、どのカレンダーにも回る印を出し、押しても進まない', (tester) async {
    final checked = Completer<chopper.Response<GroupCalendars>>();
    when(() => app.mockApi.apiV1GroupsGroupIdCalendarsGet(groupId: 'g1'))
        .thenAnswer((_) => checked.future);
    await app.pump(tester, '/groups/g1/console/calendar', settle: false);
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsNWidgets(2));
    await tester.tap(find.text('イベントのカレンダー'));
    await tester.pump();
    expect(app.location, '/groups/g1/console/calendar');

    checked.complete(response(200, groupCalendars()));
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('カレンダーを押すと、その ID を変える画面へ進む', (tester) async {
    await app.pump(tester, '/groups/g1/console/calendar');

    await tester.tap(find.text('イベントのカレンダー'));
    await tester.pumpAndSettle();

    expect(app.location, '/groups/g1/console/calendar/events');
  });

  testWidgets('ほかのタブから戻ってくると、読めるかを確かめ直す', (tester) async {
    await app.pump(tester, '/groups/g1/console/calendar');
    app.answerCalendars(groupCalendars(eventsReadable: false));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(find.text('サービスアカウントに共有されていません'), findsOneWidget);
  });
}
