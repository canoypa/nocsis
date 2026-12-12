// 字形の描き方が OS で違い、macOS で撮った画像は CI の ubuntu と合わない
@TestOn('linux')
library;

import 'dart:async';

import 'package:chopper/chopper.dart' as chopper;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocsis/components/panes.dart';
import 'package:nocsis/features/console/group/page.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/current_group_id.dart';
import 'package:nocsis/themes/app.dart';

import '../../../helpers/app_fonts.dart';
import '../../../helpers/mock_api_client.dart';

chopper.Response<T> _response<T>(int status, [T? body]) =>
    chopper.Response(http.Response('', status), body);

void main() {
  setUpAll(() async {
    await loadAppFonts();
    registerFallbackValue(const GroupPatchJson());
  });

  Future<MockApi> pumpPage(
    WidgetTester tester, {
    required Size size,
    Future<chopper.Response<Group>>? group,
    bool settle = true,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final mockApi = MockApi();
    when(() => mockApi.apiV1GroupsIdGet(id: 'g1')).thenAnswer(
      (_) async =>
          await group ??
          _response(
            200,
            const Group(
              id: 'g1',
              name: '3年1組',
              classesCalendarId: 'classes',
              eventsCalendarId: 'events',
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

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWith((ref) async => mockApi),
          currentGroupIdProvider.overrideWithValue('g1'),
        ],
        retry: (_, _) => null,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: lightTheme,
          home: const Scaffold(body: PaneScrollView(child: ConsoleGroupPage())),
        ),
      ),
    );
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump(const Duration(milliseconds: 500));
    }
    return mockApi;
  }

  for (final (name, size) in [
    ('compact', const Size(412, 915)),
    ('expanded', const Size(1280, 900)),
  ]) {
    testWidgets('グループ名を読み込んだとき ($name)', (tester) async {
      await pumpPage(tester, size: size);

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/$name.png'),
      );
    });

    testWidgets('グループ名を保存できなかったとき ($name)', (tester) async {
      final mockApi = await pumpPage(tester, size: size);
      when(
        () => mockApi.apiV1GroupsIdPatch(
          id: 'g1',
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => _response<Group>(500));
      await tester.enterText(find.byType(TextField), '3年2組');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, '保存'));
      await tester.pumpAndSettle();
      // 選択のつまみがエラーの文に重ならないよう、欄から焦点を外して撮る
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/${name}_error.png'),
      );
    });

    testWidgets('グループ名を保存したとき ($name)', (tester) async {
      final mockApi = await pumpPage(tester, size: size);
      when(
        () => mockApi.apiV1GroupsIdPatch(
          id: 'g1',
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => _response<Group>(200));
      await tester.enterText(find.byType(TextField), '3年2組');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, '保存'));
      await tester.pumpAndSettle();
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/${name}_saved.png'),
      );
    });

    testWidgets('グループを読み込んでいるとき ($name)', (tester) async {
      await pumpPage(
        tester,
        size: size,
        group: Completer<chopper.Response<Group>>().future,
        settle: false,
      );

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/${name}_loading.png'),
      );
    });

    testWidgets('グループを読み込めなかったとき ($name)', (tester) async {
      await pumpPage(tester, size: size, group: Future.value(_response(500)));

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/${name}_load_error.png'),
      );
    });
  }
}
