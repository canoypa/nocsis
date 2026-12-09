// 字形の描き方が OS で違い、macOS で撮った画像は CI の ubuntu と合わない
@TestOn('linux')
library;

import 'dart:async';

import 'package:chopper/chopper.dart' as chopper;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocsis/generated/api_client/api.enums.swagger.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';

import '../../../helpers/app_fonts.dart';
import 'test_app.dart';

void main() {
  late CalendarTestApp app;

  setUpAll(() async {
    await loadAppFonts();
    registerFallbackValue(const GroupCalendarPutJson(calendarId: ''));
    registerFallbackValue(ApiV1GroupsGroupIdCalendarsKindPutKind.events);
  });
  setUp(() => app = CalendarTestApp());
  tearDown(() => app.dispose());

  for (final (name, size) in [
    ('compact', const Size(412, 915)),
    ('expanded', const Size(1280, 900)),
  ]) {
    testWidgets('一覧で、読めないカレンダーがあるとき ($name)', (tester) async {
      app.answerCalendars(groupCalendars(eventsReadable: false));
      await app.pump(tester, '/groups/g1/console/calendar', size: size);

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/list_$name.png'),
      );
    });

    testWidgets('一覧を読み込んでいるとき ($name)', (tester) async {
      when(
        () => app.mockApi.apiV1GroupsGroupIdCalendarsGet(groupId: 'g1'),
      ).thenAnswer((_) => Completer<chopper.Response<GroupCalendars>>().future);
      await app.pump(
        tester,
        '/groups/g1/console/calendar',
        size: size,
        settle: false,
      );
      await tester.pump(const Duration(milliseconds: 500));

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/list_loading_$name.png'),
      );
    });

    testWidgets('一覧を読み込めなかったとき ($name)', (tester) async {
      when(() => app.mockApi.apiV1GroupsGroupIdCalendarsGet(groupId: 'g1'))
          .thenAnswer((_) async => response(500));
      await app.pump(tester, '/groups/g1/console/calendar', size: size);

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/list_error_$name.png'),
      );
    });

    testWidgets('ID を変える画面で、共有されていないとき ($name)', (tester) async {
      when(
        () => app.mockApi.apiV1GroupsGroupIdCalendarsKindPut(
          groupId: 'g1',
          kind: any(named: 'kind'),
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => unshared('other@example.com'));
      await app.pump(tester, '/groups/g1/console/calendar/events', size: size);
      await tester.enterText(find.byType(TextField), 'other@example.com');
      await tester.pump();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/calendar_id_unshared_$name.png'),
      );
    });
  }
}
