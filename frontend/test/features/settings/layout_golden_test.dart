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
import 'package:nocsis/features/settings/google_account_swap_provider.dart';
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
        const Me(
          memberships: [
            Membership(
              group: MembershipGroup(id: 'g1', name: '3年1組'),
              permissions: [Permission.groupRead],
            ),
          ],
        ),
      ),
    );
    container = ProviderContainer(
      overrides: [
        firebaseAuthProvider.overrideWithValue(
          MockFirebaseAuth(
            signedIn: true,
            mockUser: MockUser(
              uid: 'u1',
              email: 'sensei@example.com',
              displayName: '先生',
            ),
          ),
        ),
        // モックユーザーのアバターは外部の画像で、テストでは読み込めずに失敗する
        authProvider.overrideWith((ref) => const Stream.empty()),
        apiClientProvider.overrideWith((ref) async => mockApi),
      ],
      retry: (_, _) => null,
    );
  });

  tearDown(() => container.dispose());

  Future<void> pumpSettings(
    WidgetTester tester, {
    required Size size,
    required String location,
  }) async {
    tester.view.physicalSize = size;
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
    await tester.pumpAndSettle();
  }

  const pages = {
    'top': '/groups/g1/settings',
    'password': '/groups/g1/settings/password',
    'email': '/groups/g1/settings/email',
  };
  const sizes = {'compact': Size(400, 800), 'expanded': Size(1280, 800)};

  for (final MapEntry(key: size, value: viewSize) in sizes.entries) {
    for (final MapEntry(key: page, value: location) in pages.entries) {
      testWidgets('$size $page', (tester) async {
        await pumpSettings(tester, size: viewSize, location: location);

        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/${size}_$page.png'),
        );
      });
    }

    testWidgets('$size Google の連携に失敗したとき', (tester) async {
      await pumpSettings(tester, size: viewSize, location: pages['top']!);
      container
          .read(googleAccountSwapProblemProvider.notifier)
          .set(
            '選択した Google アカウントは、すでに別のユーザーと連携されています。別の Google アカウントを選択してください。',
          );
      await tester.pumpAndSettle();

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/${size}_google_linked.png'),
      );
    });
  }
}
