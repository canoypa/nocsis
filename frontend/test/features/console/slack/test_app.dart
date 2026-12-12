import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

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

chopper.Response<T> response<T>(int status, [T? body]) =>
    chopper.Response(http.Response('', status), body);

/// 2xx でない返事。本文はエラーとして生のまま届く
chopper.Response<T> failed<T>(int status, Object body) => chopper.Response(
  http.Response.bytes(
    utf8.encode(jsonEncode(body)),
    status,
    headers: {'content-type': 'application/json; charset=utf-8'},
  ),
  null,
);

SlackTokenCheck slackCheck({
  bool chatWrite = true,
  bool chatWriteCustomize = true,
  bool usersRead = true,
  bool channelsRead = true,
  bool teamRead = true,
}) => SlackTokenCheck(
  authenticated: true,
  workspace: SlackTokenCheck$Workspace(
    id: 'T0SAKURA',
    name: 'さくら小学校',
    url: 'https://sakura-shogakko.slack.com/',
    // backend は team:read があるときだけアイコンを返す
    icon: teamRead ? workspaceIcon : null,
  ),
  botName: 'nocsis',
  scopes: SlackTokenCheck$Scopes(
    chatWrite: chatWrite,
    chatWriteCustomize: chatWriteCustomize,
    usersRead: usersRead,
    channelsRead: channelsRead,
    teamRead: teamRead,
  ),
);

const unauthenticated = SlackTokenCheck(authenticated: false);

const workspaceIcon = 'https://avatars.slack-edge.com/sakura_68.png';

/// ワークスペースのアイコンを、読みに行かずに出せるよう画像のキャッシュに入れておく。
/// テストでは外へ読みに行けず、頭文字の代わりの形になる
Future<void> cacheWorkspaceIcon(WidgetTester tester) =>
    tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder)
        ..drawRect(
          const Rect.fromLTWH(0, 0, 68, 68),
          Paint()..color = const Color(0xFFF2B8C6),
        )
        ..drawCircle(const Offset(34, 34), 18, Paint()..color = Colors.white);
      final image = await recorder.endRecording().toImage(68, 68);
      tester.binding.imageCache.putIfAbsent(
        const NetworkImage(workspaceIcon),
        () => OneFrameImageStreamCompleter(
          SynchronousFuture(ImageInfo(image: image)),
        ),
      );
    });

Group slackGroup({
  String slackEventChannelId = 'C0GENERAL',
  bool daydutyNotificationEnabled = true,
  bool eventNotificationEnabled = true,
}) => Group(
  id: 'g1',
  name: '3年1組',
  classesCalendarId: 'classes',
  eventsCalendarId: 'events',
  slackEventChannelId: slackEventChannelId,
  daydutyNotificationEnabled: daydutyNotificationEnabled,
  eventNotificationEnabled: eventNotificationEnabled,
  weatherPoint: const WeatherPoint(
    lat: 0,
    lon: 0,
    municipality: WeatherMunicipality(
      code: '131016',
      prefecture: '東京都',
      name: '千代田区',
    ),
  ),
);

const channels = SlackChannels(
  listable: true,
  items: [
    SlackChannel(id: 'C0GENERAL', name: 'general'),
    SlackChannel(id: 'C0EVENTS', name: '行事'),
    SlackChannel(id: 'C0RANDOM', name: 'random'),
  ],
);

/// 管理者として、Slack 連携の画面の URL を開くアプリ
class SlackTestApp {
  final mockApi = MockApi();
  late final ProviderContainer container;

  SlackTestApp() {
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
    answerIntegration(const SlackIntegration(registered: false));
    answerGroup(slackGroup());
    answerChannels(channels);
    answerResults(const SlackNotificationResults());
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

  void answerIntegration(SlackIntegration integration) =>
      when(() => mockApi.apiV1GroupsGroupIdSlackIntegrationGet(groupId: 'g1'))
          .thenAnswer((_) async => response(200, integration));

  void answerGroup(Group group) =>
      when(() => mockApi.apiV1GroupsIdGet(id: 'g1'))
          .thenAnswer((_) async => response(200, group));

  void answerChannels(SlackChannels channels) =>
      when(() => mockApi.apiV1GroupsGroupIdSlackChannelsGet(groupId: 'g1'))
          .thenAnswer((_) async => response(200, channels));

  void answerResults(SlackNotificationResults results) => when(
    () => mockApi.apiV1GroupsGroupIdSlackNotificationResultsGet(groupId: 'g1'),
  ).thenAnswer((_) async => response(200, results));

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
