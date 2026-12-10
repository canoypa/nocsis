import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';

import '../test_app.dart';

void main() {
  late SlackTestApp app;

  setUpAll(() => registerFallbackValue(const GroupPatchJson()));
  setUp(() {
    app = SlackTestApp();
    app.answerIntegration(
      SlackIntegration(registered: true, check: slackCheck()),
    );
  });
  tearDown(() => app.dispose());

  const page = '/groups/g1/console/slack/channel';

  void answerPatch(int status) => when(
    () => app.mockApi.apiV1GroupsIdPatch(
      id: 'g1',
      body: any(named: 'body'),
    ),
  ).thenAnswer((_) async => response<Group>(status));

  testWidgets('公開チャンネルを一覧し、今の送り先を選んだ形で出す', (tester) async {
    await app.pump(tester, page);

    expect(app.location, page);
    expect(find.text('# general'), findsOneWidget);
    expect(find.text('# 行事'), findsOneWidget);
    final general = tester.widget<RadioListTile<String>>(
      find.widgetWithText(RadioListTile<String>, '# general'),
    );
    expect(general.value, 'C0GENERAL');
    expect(
      tester
          .widget<RadioGroup<String>>(find.byType(RadioGroup<String>))
          .groupValue,
      'C0GENERAL',
    );
  });

  testWidgets('ボットが参加していないチャンネルには、追加が必要と出す', (tester) async {
    await app.pump(tester, page);

    expect(
      find.descendant(
        of: find.widgetWithText(RadioListTile<String>, '# random'),
        matching: find.text('ボットの追加が必要です。'),
      ),
      findsOneWidget,
    );
    expect(find.text('ボットの追加が必要です。'), findsOneWidget);
  });

  testWidgets('検索すると、名前に含むチャンネルだけを出す', (tester) async {
    await app.pump(tester, page);

    await tester.enterText(find.byType(TextField), 'RAN');
    await tester.pump();

    expect(find.text('# random'), findsOneWidget);
    expect(find.text('# general'), findsNothing);
  });

  testWidgets('選ぶと保存して、Slack 連携の画面へ戻る', (tester) async {
    answerPatch(200);
    await app.pump(tester, page);

    await tester.tap(find.text('# 行事'));
    await tester.pumpAndSettle();

    verify(
      () => app.mockApi.apiV1GroupsIdPatch(
        id: 'g1',
        body: const GroupPatchJson(slackEventChannelId: 'C0EVENTS'),
      ),
    ).called(1);
    expect(app.location, '/groups/g1/console/slack');
  });

  testWidgets('保存できなければ、そう知らせて残る', (tester) async {
    answerPatch(500);
    await app.pump(tester, page);

    await tester.tap(find.text('# 行事'));
    await tester.pumpAndSettle();

    expect(app.location, page);
    expect(find.text('保存できませんでした。'), findsOneWidget);
  });

  testWidgets('channels:read が無ければ、チャンネル ID を入れて保存する', (tester) async {
    app.answerIntegration(
      SlackIntegration(
        registered: true,
        check: slackCheck(channelsRead: false),
      ),
    );
    answerPatch(200);
    await app.pump(tester, page);

    expect(find.text('送り先のチャンネル ID'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'C0GENERAL'), findsOneWidget);

    await tester.enterText(find.byType(TextField), ' C0OTHER ');
    await tester.pump();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    verify(
      () => app.mockApi.apiV1GroupsIdPatch(
        id: 'g1',
        body: const GroupPatchJson(slackEventChannelId: 'C0OTHER'),
      ),
    ).called(1);
    expect(app.location, '/groups/g1/console/slack');
  });

  testWidgets('ID を変えていなければ保存できない', (tester) async {
    app.answerIntegration(
      SlackIntegration(
        registered: true,
        check: slackCheck(channelsRead: false),
      ),
    );
    await app.pump(tester, page);

    final save = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '保存'),
    );
    expect(save.onPressed, isNull);
  });

  testWidgets('トークンが無効でも、チャンネル ID を入れて保存できる', (tester) async {
    app.answerIntegration(
      const SlackIntegration(registered: true, check: unauthenticated),
    );
    await app.pump(tester, page);

    await tester.enterText(find.byType(TextField), 'C0OTHER');
    await tester.pump();

    final save = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '保存'),
    );
    expect(save.onPressed, isNotNull);
  });

  testWidgets('一覧を読めないと分かれば、チャンネル ID を入れてもらう', (tester) async {
    app.answerChannels(const SlackChannels(listable: false, items: []));
    await app.pump(tester, page);

    expect(find.text('送り先のチャンネル ID'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'C0GENERAL'), findsOneWidget);
  });
}
