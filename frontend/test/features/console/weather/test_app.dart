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

const municipalities = [
  Municipality(code: '011002', prefecture: '北海道', name: '札幌市'),
  Municipality(code: '131016', prefecture: '東京都', name: '千代田区'),
  Municipality(code: '132063', prefecture: '東京都', name: '府中市'),
  Municipality(code: '342084', prefecture: '広島県', name: '府中市'),
  Municipality(code: '343021', prefecture: '広島県', name: '府中町'),
];

Group groupWith(Municipality municipality) => Group(
  id: 'g1',
  name: '3年1組',
  classesCalendarId: 'classes',
  eventsCalendarId: 'events',
  daydutyStartDate: '2026-04-06',
  slackEventChannelId: '',
  daydutyNotificationEnabled: true,
  eventNotificationEnabled: true,
  weatherPoint: WeatherPoint(
    lat: 0,
    lon: 0,
    municipality: WeatherMunicipality(
      code: municipality.code,
      prefecture: municipality.prefecture,
      name: municipality.name,
    ),
  ),
);

/// 管理者として、気象データ連携の画面の URL を開くアプリ。地点は千代田区が保存されている
class WeatherTestApp {
  final mockApi = MockApi();
  late final ProviderContainer container;

  WeatherTestApp() {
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
    answerGroup(municipalities[1]);
    when(() => mockApi.apiV1MunicipalitiesGet()).thenAnswer(
      (_) async => response(200, const Municipalities(items: municipalities)),
    );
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

  void answerGroup(Municipality municipality) =>
      when(() => mockApi.apiV1GroupsIdGet(id: 'g1'))
          .thenAnswer((_) async => response(200, groupWith(municipality)));

  Future<void> pump(
    WidgetTester tester, {
    Size? size,
    bool settle = true,
  }) async {
    tester.view.physicalSize = size ?? const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.binding.platformDispatcher.defaultRouteNameTestValue =
        '/groups/g1/console/weather';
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

Finder field(String label) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.decoration?.labelText == label,
);

// DropdownMenu の欄は label を InputDecoration の label に持つ
Finder prefectureField() => find.descendant(
  of: find.byType(DropdownMenu<String>),
  matching: find.byType(TextField),
);

Future<void> typeMunicipality(WidgetTester tester, String text) async {
  await tester.tap(field('市区町村'));
  await tester.pumpAndSettle();
  await tester.enterText(field('市区町村'), text);
  await tester.pumpAndSettle();
}

/// 都道府県を消して欄から離れ、市区町村を全国から選べるようにする
Future<void> clearPrefecture(WidgetTester tester) async {
  await tester.tap(prefectureField());
  await tester.pumpAndSettle();
  await tester.enterText(prefectureField(), '');
  await tester.pumpAndSettle();
  // 欄の外を押してメニューを閉じ、欄から離れる
  await tester.tap(find.text('気象データを取得する地点'));
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
}
