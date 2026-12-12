// 字形の描き方が OS で違い、macOS で撮った画像は CI の ubuntu と合わない
@TestOn('linux')
library;

import 'package:chopper/chopper.dart' as chopper;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocsis/features/console/members/edit_teacher_dialog.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/current_group_id.dart';

import '../../../helpers/app_fonts.dart';
import '../../../helpers/dialog_route.dart';
import '../../../helpers/mock_api_client.dart';

chopper.Response<T> _response<T>(int status, [T? body]) =>
    chopper.Response(http.Response('', status), body);

void main() {
  setUpAll(() async {
    await loadAppFonts();
    registerFallbackValue(const TeacherPatchJson(name: ''));
  });

  Future<MockApi> pumpDialog(WidgetTester tester, {required Size size}) async {
    final mockApi = MockApi();
    when(() => mockApi.apiV1GroupsGroupIdTeachersGet(groupId: 'g1')).thenAnswer(
      (_) async => _response(
        200,
        const Teachers(
          items: [Teacher(id: 't1', name: '先生 花子')],
        ),
      ),
    );
    when(() => mockApi.apiV1GroupsGroupIdMembersGet(groupId: 'g1'))
        .thenAnswer((_) async => _response(200, const Members(items: [])));
    when(() => mockApi.apiV1GroupsGroupIdSlackMembersGet(groupId: 'g1'))
        .thenAnswer(
          (_) async => _response(
            200,
            const SlackMembers(
              listable: true,
              items: [
                SlackMember(
                  slackUserId: 'U1',
                  displayName: 'hanako',
                  realName: '先生 花子',
                ),
              ],
            ),
          ),
        );
    when(() => mockApi.apiV1GroupsGroupIdSlackLinksGet(groupId: 'g1'))
        .thenAnswer(
          (_) async => _response(
            200,
            const SlackLinks(
              items: [SlackLink(memberId: 't1', slackUserId: 'U1')],
            ),
          ),
        );

    await pumpDialogRoute(
      tester,
      size: size,
      overrides: [apiClientProvider.overrideWith((ref) async => mockApi)],
      dialog: ProviderScope(
        overrides: [currentGroupIdProvider.overrideWithValue('g1')],
        child: const EditTeacherDialog(teacherId: 't1'),
      ),
    );
    return mockApi;
  }

  for (final (name, size) in [
    ('compact', const Size(412, 915)),
    ('expanded', const Size(1280, 900)),
  ]) {
    testWidgets('Slack と連携しているグループで開いたとき ($name)', (tester) async {
      await pumpDialog(tester, size: size);

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/edit_teacher_$name.png'),
      );
    });

    testWidgets('保存できなかったとき ($name)', (tester) async {
      final mockApi = await pumpDialog(tester, size: size);
      when(
        () => mockApi.apiV1GroupsGroupIdTeachersTeacherIdPatch(
          groupId: 'g1',
          teacherId: 't1',
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => _response<Teacher>(500));
      await tester.enterText(find.widgetWithText(TextField, '名前'), '先生 花');
      await tester.pump();
      await tester.tap(find.widgetWithText(TextButton, '保存'));
      await tester.pumpAndSettle();
      // 選択のつまみがエラーの文に重ならないよう、欄から焦点を外して撮る
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/edit_teacher_${name}_error.png'),
      );
    });
  }
}
