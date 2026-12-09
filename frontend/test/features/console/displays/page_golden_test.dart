// 字形の描き方が OS で違い、macOS で撮った画像は CI の ubuntu と合わない
@TestOn('linux')
library;

import 'package:chopper/chopper.dart' as chopper;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocsis/components/panes.dart';
import 'package:nocsis/features/console/displays/page.dart';
import 'package:nocsis/generated/api_client/api.enums.swagger.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/current_group_id.dart';
import 'package:nocsis/providers/me.dart';
import 'package:nocsis/themes/app.dart';

import '../../../helpers/app_fonts.dart';
import '../../../helpers/mock_api_client.dart';

void main() {
  setUpAll(loadAppFonts);

  Future<void> pumpPage(WidgetTester tester, {required Size size}) async {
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
              name: '1年1組 黒板横',
              createdAt: DateTime(2026, 11, 1),
              removedAt: null,
            ),
            Display(
              id: 'd2',
              name: '3年2組 後方',
              createdAt: DateTime(2026, 10, 1),
              removedAt: DateTime(2026, 11, 20),
            ),
          ],
        ),
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWith((ref) async => mockApi),
          currentGroupIdProvider.overrideWithValue('g1'),
          currentUidProvider.overrideWithValue('u1'),
          meProvider('u1').overrideWith(
            (ref) async => Me(
              memberships: [
                Membership(
                  group: const MembershipGroup(id: 'g1', name: '3年1組'),
                  permissions: Permission.values.toList(),
                ),
              ],
            ),
          ),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: lightTheme,
          home: const Scaffold(
            body: PaneScrollView(child: ConsoleDisplaysPage()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('スマートフォンの幅', (tester) async {
    await pumpPage(tester, size: const Size(412, 915));

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/compact.png'),
    );
  });

  testWidgets('PC の広い幅', (tester) async {
    await pumpPage(tester, size: const Size(1280, 800));

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/wide.png'),
    );
  });
}
