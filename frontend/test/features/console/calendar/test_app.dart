import 'dart:convert';

import 'package:chopper/chopper.dart' as chopper;
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocsis/generated/api_client/api.enums.swagger.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/auth.dart';
import 'package:nocsis/providers/firebase.dart';
import 'package:nocsis/routes/router.dart';
import 'package:nocsis/themes/app.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../helpers/mock_api_client.dart';

const readerEmail = 'events-reader@nocsis.iam.gserviceaccount.com';

chopper.Response<T> response<T>(int status, [T? body]) =>
    chopper.Response(http.Response('', status), body);

/// 共有されていないカレンダーを保存しようとしたときの backend の返事。エラーの本文は生のまま届く
chopper.Response<GroupCalendar> unshared(String calendarId) => chopper.Response(
  http.Response(
    jsonEncode(GroupCalendar(calendarId: calendarId, readable: false).toJson()),
    400,
  ),
  null,
);

GroupCalendars groupCalendars({
  bool classesReadable = true,
  bool eventsReadable = true,
}) => GroupCalendars(
  readerEmail: readerEmail,
  classes: GroupCalendar(
    calendarId: 'classes@group.calendar.google.com',
    readable: classesReadable,
  ),
  events: GroupCalendar(
    calendarId: 'events@group.calendar.google.com',
    readable: eventsReadable,
  ),
);

/// 管理者として、カレンダーの画面の URL を開くアプリ
class CalendarTestApp {
  final mockApi = MockApi();
  late final ProviderContainer container;

  CalendarTestApp() {
    SharedPreferences.setMockInitialValues({});
    when(() => mockApi.apiV1MeGet()).thenAnswer(
      (_) async => response(
        200,
        Me(
          memberships: [
            Membership(
              group: const MembershipGroup(id: 'g1', name: '3年1組'),
              permissions: Permission.values.skip(1).toList(),
            ),
          ],
        ),
      ),
    );
    answerCalendars(groupCalendars());
    container = ProviderContainer(
      overrides: [
        firebaseAuthProvider.overrideWithValue(
          MockFirebaseAuth(signedIn: true),
        ),
        // モックユーザーのアバターは外部の画像で、テストでは読み込めずに失敗する
        authProvider.overrideWith((ref) => const Stream.empty()),
        apiClientProvider.overrideWith((ref) async => mockApi),
      ],
      retry: (_, _) => null,
    );
  }

  void answerCalendars(GroupCalendars calendars) =>
      when(() => mockApi.apiV1GroupsGroupIdCalendarsGet(groupId: 'g1'))
          .thenAnswer((_) async => response(200, calendars));

  Future<void> pump(
    WidgetTester tester,
    String location, {
    Size? size,
    bool settle = true,
  }) async {
    tester.view.physicalSize = size ?? const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.binding.platformDispatcher.defaultRouteNameTestValue = location;
    addTearDown(
      tester.binding.platformDispatcher.clearDefaultRouteNameTestValue,
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: Consumer(
          builder: (context, ref, child) => MaterialApp.router(
            debugShowCheckedModeBanner: false,
            theme: lightTheme,
            routerConfig: ref.watch(routerProvider),
          ),
        ),
      ),
    );
    // 読み込み中の印は回り続けるので、待ち終わらない
    settle ? await tester.pumpAndSettle() : await tester.pump();
  }

  String get location =>
      container.read(routerProvider).routeInformationProvider.value.uri.path;

  void dispose() => container.dispose();
}
