// 字形の描き方が OS で違い、macOS で撮った画像は CI の ubuntu と合わない
@TestOn('linux')
library;

import 'package:chopper/chopper.dart' as chopper;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocsis/features/console/members/import_members/page.dart';
import 'package:nocsis/features/console/members/text_file_provider.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/current_group_id.dart';
import 'package:nocsis/themes/app.dart';

import '../../../../helpers/app_fonts.dart';
import '../../../../helpers/mock_api_client.dart';

chopper.Response<T> _response<T>(int status, [T? body]) =>
    chopper.Response(http.Response('', status), body);

void main() {
  setUpAll(loadAppFonts);

  Future<void> pumpPage(
    WidgetTester tester, {
    required Size size,
    TextFile? file,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final mockApi = MockApi();
    when(() => mockApi.apiV1GroupsGroupIdMembersGet(groupId: 'g1')).thenAnswer(
      (_) async => _response(
        200,
        const Members(
          items: [
            Member(id: 'm1', number: 1, name: '生徒 一郎'),
            Member(id: 'm2', number: 2, name: '生徒 二郎'),
          ],
        ),
      ),
    );
    when(() => mockApi.apiV1GroupsGroupIdTeachersGet(groupId: 'g1'))
        .thenAnswer((_) async => _response(200, const Teachers(items: [])));
    when(() => mockApi.apiV1GroupsGroupIdSlackMembersGet(groupId: 'g1'))
        .thenAnswer((_) async => _response<SlackMembers>(409));
    when(() => mockApi.apiV1GroupsGroupIdSlackLinksGet(groupId: 'g1'))
        .thenAnswer((_) async => _response(200, const SlackLinks(items: [])));
    when(
      () => mockApi.apiV1GroupsGroupIdMembersPost(
        groupId: 'g1',
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async => _response<Members>(500));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWith((ref) async => mockApi),
          currentGroupIdProvider.overrideWithValue('g1'),
          textFilePickerProvider.overrideWithValue(
            ({required accept}) async => file,
          ),
        ],
        retry: (_, _) => null,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: lightTheme,
          home: const ImportMembersPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    if (file != null) {
      await tester.tap(find.text('CSV ファイルを選択'));
      await tester.pumpAndSettle();
    }
  }

  for (final (name, size) in [
    ('compact', const Size(412, 915)),
    ('expanded', const Size(1280, 900)),
  ]) {
    testWidgets('CSV ファイルを選ぶ前 ($name)', (tester) async {
      await pumpPage(tester, size: size);

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/$name.png'),
      );
    });

    testWidgets('CSV ファイルを読んだとき ($name)', (tester) async {
      await pumpPage(
        tester,
        size: size,
        file: (name: 'メンバー.csv', text: '名前\n生徒 三郎\n生徒 四郎\n生徒 五郎'),
      );

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/${name}_read.png'),
      );
    });

    testWidgets('CSV ファイルに直す行があるとき ($name)', (tester) async {
      await pumpPage(
        tester,
        size: size,
        file: (name: 'メンバー.csv', text: '名前\n生徒 三郎\n${'長' * 51}\n生徒 五郎'),
      );

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/${name}_problem.png'),
      );
    });

    testWidgets('追加できなかったとき ($name)', (tester) async {
      await pumpPage(
        tester,
        size: size,
        file: (name: 'メンバー.csv', text: '名前\n生徒 三郎\n生徒 四郎\n生徒 五郎'),
      );
      await tester.tap(find.widgetWithText(FilledButton, '追加'));
      await tester.pumpAndSettle();

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/${name}_failed.png'),
      );
    });
  }
}
