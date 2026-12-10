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

  testWidgets('読み込むまでは、変更を押せない', (tester) async {
    final loaded = Completer<chopper.Response<GroupCalendars>>();
    when(() => app.mockApi.apiV1GroupsGroupIdCalendarsGet(groupId: 'g1'))
        .thenAnswer((_) => loaded.future);
    await app.pump(tester, '/groups/g1/console/calendar', settle: false);
    await tester.pump();

    final buttons = tester.widgetList<TextButton>(
      find.widgetWithText(TextButton, '変更する'),
    );
    expect(buttons, hasLength(2));
    expect(buttons.every((b) => b.onPressed == null), isTrue);

    loaded.complete(response(200, groupCalendars()));
    await tester.pumpAndSettle();
  });

  testWidgets('変更すると、そのカレンダーの ID を変える画面へ進む', (tester) async {
    await app.pump(tester, '/groups/g1/console/calendar');

    await tester.tap(find.widgetWithText(TextButton, '変更する').last);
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
