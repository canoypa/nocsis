// 字形の描き方が OS で違い、macOS で撮った画像は CI の ubuntu と合わない
@TestOn('linux')
library;

import 'package:chopper/chopper.dart' as chopper;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocsis/features/console/displays/page.dart';
import 'package:nocsis/features/console/displays/rename_dialog.dart';
import 'package:nocsis/generated/api_client/api.enums.swagger.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/current_group_id.dart';
import 'package:nocsis/providers/me.dart';
import 'package:nocsis/routes/dialog_page.dart';
import 'package:nocsis/themes/app.dart';

import '../../../helpers/app_fonts.dart';
import '../../../helpers/mock_api_client.dart';

void main() {
  setUpAll(() async {
    await loadAppFonts();
    registerFallbackValue(const DisplayPatchJson(name: ''));
  });

  Future<MockApi> pumpDialog(
    WidgetTester tester, {
    required Size size,
    String displayId = 'd1',
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final mockApi = MockApi();
    when(() => mockApi.apiV1GroupsGroupIdDisplaysGet(groupId: 'g1')).thenAnswer(
      (_) async => chopper.Response(
        http.Response('', 200),
        Displays(
          items: [
            Display(
              id: 'd1',
              name: 'ディスプレイ 1',
              createdAt: DateTime(2026, 11, 1),
              removedAt: null,
            ),
          ],
        ),
      ),
    );
    final router = GoRouter(
      initialLocation: '/displays/$displayId/rename',
      routes: [
        GoRoute(
          path: '/displays',
          builder: (context, state) => ProviderScope(
            overrides: [currentGroupIdProvider.overrideWithValue('g1')],
            child: const Scaffold(
              body: SingleChildScrollView(child: ConsoleDisplaysPage()),
            ),
          ),
          routes: [
            GoRoute(
              path: ':displayId/rename',
              pageBuilder: (context, state) => DialogPage(
                key: state.pageKey,
                goParent: (context) => context.go('/displays'),
                child: ProviderScope(
                  overrides: [currentGroupIdProvider.overrideWithValue('g1')],
                  child: RenameDisplayDialog(
                    displayId: state.pathParameters['displayId']!,
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWith((ref) async => mockApi),
          currentUidProvider.overrideWithValue('u1'),
          meProvider('u1').overrideWith(
            (ref) async => const Me(
              memberships: [
                Membership(
                  group: MembershipGroup(id: 'g1', name: '3年1組'),
                  permissions: Permission.values,
                ),
              ],
            ),
          ),
        ],
        child: MaterialApp.router(
          debugShowCheckedModeBanner: false,
          theme: lightTheme,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return mockApi;
  }

  for (final (name, size) in [
    ('compact', const Size(412, 915)),
    ('expanded', const Size(1280, 900)),
  ]) {
    testWidgets('開いたとき ($name)', (tester) async {
      await pumpDialog(tester, size: size);

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/rename_$name.png'),
      );
    });

    testWidgets('変えられなかったとき ($name)', (tester) async {
      final mockApi = await pumpDialog(tester, size: size);
      when(
        () => mockApi.apiV1GroupsGroupIdDisplaysDisplayIdPatch(
          groupId: 'g1',
          displayId: 'd1',
          body: any(named: 'body'),
        ),
      ).thenAnswer(
        (_) async => chopper.Response<Display>(http.Response('', 500), null),
      );
      await tester.enterText(find.byType(TextField), 'ディスプレイ 2');
      await tester.pump();
      await tester.tap(find.widgetWithText(TextButton, '保存'));
      await tester.pumpAndSettle();
      // 選択のつまみがエラーの文に重ならないよう、欄から焦点を外して撮る
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/rename_${name}_error.png'),
      );
    });

    testWidgets('見つからないとき ($name)', (tester) async {
      await pumpDialog(tester, size: size, displayId: 'd9');

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/rename_${name}_not_found.png'),
      );
    });
  }
}
