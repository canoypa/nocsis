// 字形の描き方が OS で違い、macOS で撮った画像は CI の ubuntu と合わない
@TestOn('linux')
library;

import 'package:chopper/chopper.dart' as chopper;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocsis/features/console/members/add_teacher_dialog.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/current_group_id.dart';

import '../../../helpers/app_fonts.dart';
import '../../../helpers/dialog_route.dart';
import '../../../helpers/mock_api_client.dart';

void main() {
  setUpAll(loadAppFonts);

  for (final (name, size) in [
    ('compact', const Size(412, 915)),
    ('expanded', const Size(1280, 900)),
  ]) {
    testWidgets('Slack と連携していないグループで開いたとき ($name)', (tester) async {
      final mockApi = MockApi();
      when(() => mockApi.apiV1GroupsGroupIdSlackMembersGet(groupId: 'g1'))
          .thenAnswer(
            (_) async =>
                chopper.Response<SlackMembers>(http.Response('', 409), null),
          );

      await pumpDialogRoute(
        tester,
        size: size,
        overrides: [apiClientProvider.overrideWith((ref) async => mockApi)],
        dialog: ProviderScope(
          overrides: [currentGroupIdProvider.overrideWithValue('g1')],
          child: const AddTeacherDialog(),
        ),
      );

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/add_teacher_$name.png'),
      );
    });
  }
}
