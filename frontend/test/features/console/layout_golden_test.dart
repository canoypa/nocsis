// 字形の描き方が OS で違い、macOS で撮った画像は CI の ubuntu と合わない
@TestOn('linux')
library;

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

import '../../helpers/app_fonts.dart';
import '../../helpers/mock_api_client.dart';

chopper.Response<T> _response<T>(int status, [T? body]) =>
    chopper.Response(http.Response('', status), body);

void main() {
  late ProviderContainer container;

  setUpAll(loadAppFonts);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    final mockApi = MockApi();
    when(() => mockApi.apiV1MeGet()).thenAnswer(
      (_) async => _response(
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
    when(() => mockApi.apiV1GroupsIdGet(id: 'g1')).thenAnswer(
      (_) async => _response(
        200,
        const Group(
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
              code: '131016',
              prefecture: '東京都',
              name: '千代田区',
            ),
          ),
        ),
      ),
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
  });

  tearDown(() => container.dispose());

  Future<void> pumpConsole(WidgetTester tester, {required Size size}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.binding.platformDispatcher.defaultRouteNameTestValue =
        '/groups/g1/console';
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
    await tester.pumpAndSettle();
  }

  testWidgets('広い幅はドロワー', (tester) async {
    await pumpConsole(tester, size: const Size(1280, 800));

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/nav_expanded.png'),
    );
  });

  testWidgets('中くらいの幅はレール', (tester) async {
    await pumpConsole(tester, size: const Size(900, 800));

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/nav_medium.png'),
    );
  });

  testWidgets('狭い幅はメニューから開く', (tester) async {
    await pumpConsole(tester, size: const Size(400, 800));
    await tester.tap(find.byTooltip('メニュー'));
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/nav_compact.png'),
    );
  });
}
