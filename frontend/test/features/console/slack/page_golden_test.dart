// 字形の描き方が OS で違い、macOS で撮った画像は CI の ubuntu と合わない
@TestOn('linux')
library;

import 'dart:async';

import 'package:chopper/chopper.dart' as chopper;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';

import '../../../helpers/app_fonts.dart';
import 'test_app.dart';

void main() {
  late SlackTestApp app;

  setUpAll(() async {
    await loadAppFonts();
    registerFallbackValue(const SlackBotTokenJson(token: ''));
  });
  setUp(() => app = SlackTestApp());
  tearDown(() => app.dispose());

  const page = '/groups/g1/console/slack';

  Future<void> expectGolden(String name) => expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('goldens/$name.png'),
  );

  for (final (name, size) in [
    ('compact', const Size(412, 915)),
    ('expanded', const Size(1280, 900)),
  ]) {
    testWidgets('登録していないとき ($name)', (tester) async {
      await app.pump(tester, page, size: size);

      await expectGolden('unregistered_$name');
    });

    testWidgets('登録していて、任意の権限が足りないとき ($name)', (tester) async {
      app.answerIntegration(
        SlackIntegration(
          registered: true,
          check: slackCheck(channelsRead: false, teamRead: false),
        ),
      );
      await app.pump(tester, page, size: size);

      await expectGolden('registered_partial_$name');
    });

    testWidgets('読み込んでいるとき ($name)', (tester) async {
      when(
        () => app.mockApi.apiV1GroupsGroupIdSlackIntegrationGet(groupId: 'g1'),
      ).thenAnswer(
        (_) => Completer<chopper.Response<SlackIntegration>>().future,
      );
      await app.pump(tester, page, size: size, settle: false);
      await tester.pump(const Duration(milliseconds: 500));

      await expectGolden('loading_$name');
    });

    testWidgets('登録していて、権限がすべてあるとき ($name)', (tester) async {
      app.answerIntegration(
        SlackIntegration(registered: true, check: slackCheck()),
      );
      await cacheWorkspaceIcon(tester);
      await app.pump(tester, page, size: size);

      await expectGolden('registered_$name');
    });

    testWidgets('送り先にボットが参加していないとき ($name)', (tester) async {
      app.answerIntegration(
        SlackIntegration(registered: true, check: slackCheck()),
      );
      app.answerGroup(slackGroup(slackEventChannelId: 'C0RANDOM'));
      await cacheWorkspaceIcon(tester);
      await app.pump(tester, page, size: size);
      await tester.ensureVisible(find.text('# random'));
      await tester.pumpAndSettle();

      await expectGolden('channel_bot_missing_$name');
    });

    testWidgets('登録の解除を確かめるとき ($name)', (tester) async {
      app.answerIntegration(
        SlackIntegration(registered: true, check: slackCheck()),
      );
      await cacheWorkspaceIcon(tester);
      await app.pump(tester, page, size: size);
      await tester.tap(find.text('登録を解除'));
      await tester.pumpAndSettle();

      await expectGolden('remove_$name');
    });

    testWidgets('送り先のチャンネルを選ぶとき ($name)', (tester) async {
      app.answerIntegration(
        SlackIntegration(registered: true, check: slackCheck()),
      );
      await app.pump(tester, '$page/channel', size: size);

      await expectGolden('channel_list_$name');
    });

    testWidgets('送り先のチャンネルの一覧を開いたとき ($name)', (tester) async {
      app.answerIntegration(
        SlackIntegration(registered: true, check: slackCheck()),
      );
      await app.pump(tester, '$page/channel', size: size);
      await tester.tap(find.byType(DropdownMenu<String>));
      await tester.pumpAndSettle();

      await expectGolden('channel_list_open_$name');
    });

    testWidgets('送り先がアーカイブか削除されたとき ($name)', (tester) async {
      app.answerIntegration(
        SlackIntegration(registered: true, check: slackCheck()),
      );
      app.answerGroup(slackGroup(slackEventChannelId: 'C0ARCHIVED'));
      await cacheWorkspaceIcon(tester);
      await app.pump(tester, page, size: size);
      await tester.ensureVisible(find.text('送り先のチャンネル'));
      await tester.pumpAndSettle();

      await expectGolden('channel_missing_$name');
    });

    testWidgets('通知の設定 ($name)', (tester) async {
      app.answerIntegration(
        SlackIntegration(registered: true, check: slackCheck()),
      );
      await cacheWorkspaceIcon(tester);
      await app.pump(tester, page, size: size);
      await tester.ensureVisible(find.text('送り先のチャンネル'));
      await tester.pumpAndSettle();

      await expectGolden('notifications_$name');
    });

    testWidgets('送り先が未設定で、イベントの通知が入っているとき ($name)', (tester) async {
      app.answerIntegration(
        SlackIntegration(registered: true, check: slackCheck()),
      );
      app.answerGroup(slackGroup(slackEventChannelId: ''));
      await cacheWorkspaceIcon(tester);
      await app.pump(tester, page, size: size);
      await tester.ensureVisible(find.text('送り先のチャンネル'));
      await tester.pumpAndSettle();

      await expectGolden('channel_unset_$name');
    });

    testWidgets('送り先のチャンネルの画面を読み込んでいるとき ($name)', (tester) async {
      when(
        () => app.mockApi.apiV1GroupsGroupIdSlackIntegrationGet(groupId: 'g1'),
      ).thenAnswer(
        (_) => Completer<chopper.Response<SlackIntegration>>().future,
      );
      await app.pump(tester, '$page/channel', size: size, settle: false);
      await tester.pump(const Duration(milliseconds: 500));

      await expectGolden('channel_loading_$name');
    });

    testWidgets('Slack app が入っていないチャンネルを選んだとき ($name)', (tester) async {
      app.answerIntegration(
        SlackIntegration(registered: true, check: slackCheck()),
      );
      await app.pump(tester, '$page/channel', size: size);
      await tester.tap(find.byType(DropdownMenu<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('random').last);
      // Web では候補を押すと欄からフォーカスが外れる。テストの環境では外れず、カーソルが残る
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();

      await expectGolden('channel_not_joined_$name');
    });

    testWidgets('送り先のチャンネル ID を入れるとき ($name)', (tester) async {
      app.answerIntegration(
        SlackIntegration(
          registered: true,
          check: slackCheck(channelsRead: false),
        ),
      );
      await app.pump(tester, '$page/channel', size: size);

      await expectGolden('channel_id_$name');
    });

    testWidgets('トークンを貼る前 ($name)', (tester) async {
      await app.pump(tester, '$page/token', size: size);

      await expectGolden('token_empty_$name');
    });

    testWidgets('貼ったトークンに必須の権限が無いとき ($name)', (tester) async {
      when(
        () => app.mockApi.apiV1GroupsGroupIdSlackIntegrationCheckPost(
          groupId: 'g1',
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) async => response(200, slackCheck(chatWrite: false)));
      await app.pump(tester, '$page/token', size: size);
      await tester.enterText(find.byType(TextField), 'xoxb-1234-5678-abcdef');
      await tester.pumpAndSettle(const Duration(milliseconds: 500));

      await expectGolden('token_no_scope_$name');
    });
  }
}
