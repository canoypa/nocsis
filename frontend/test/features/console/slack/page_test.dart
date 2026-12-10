import 'dart:async';

import 'package:chopper/chopper.dart' as chopper;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';

import 'test_app.dart';

void main() {
  late SlackTestApp app;

  setUp(() => app = SlackTestApp());
  tearDown(() => app.dispose());

  const page = '/groups/g1/console/slack';

  testWidgets('登録していなければ、トークンを登録する画面へ進める', (tester) async {
    await app.pump(tester, page);

    expect(find.text('未登録'), findsOneWidget);
    expect(find.text('登録を解除'), findsNothing);
    expect(find.text('権限'), findsNothing);

    await tester.tap(find.text('トークンを登録'));
    await tester.pumpAndSettle();

    expect(app.location, '$page/token');
    expect(find.text('ボットトークンを登録'), findsOneWidget);
  });

  testWidgets('登録していれば、ワークスペースとボットを出し、トークンを変更する画面へ進める', (tester) async {
    app.answerIntegration(
      SlackIntegration(registered: true, check: slackCheck()),
    );
    await app.pump(tester, page);

    expect(find.text('さくら小学校'), findsOneWidget);
    expect(find.text('sakura-shogakko.slack.com\nボット @nocsis'), findsOneWidget);

    await tester.tap(find.text('トークンを変更'));
    await tester.pumpAndSettle();

    expect(find.text('ボットトークンを変更'), findsOneWidget);
  });

  testWidgets('権限がすべてあれば、一覧をたたんでチェックを出す', (tester) async {
    app.answerIntegration(
      SlackIntegration(registered: true, check: slackCheck()),
    );
    await app.pump(tester, page);

    expect(find.byIcon(Symbols.check_circle), findsOneWidget);
    expect(find.text('chat:write  必須', findRichText: true), findsNothing);
  });

  testWidgets('任意の権限が足りなければ、一覧を開いて「−」を出す', (tester) async {
    app.answerIntegration(
      SlackIntegration(
        registered: true,
        check: slackCheck(channelsRead: false, teamRead: false),
      ),
    );
    await app.pump(tester, page);

    // 見出しと、足りない2つの権限
    expect(find.byIcon(Symbols.do_not_disturb_on), findsNWidgets(3));
    expect(find.text('chat:write  必須', findRichText: true), findsOneWidget);
  });

  testWidgets('必須の権限が無ければ、見出しに ✗ を出す', (tester) async {
    app.answerIntegration(
      SlackIntegration(registered: true, check: slackCheck(chatWrite: false)),
    );
    await app.pump(tester, page);

    expect(find.byIcon(Symbols.cancel), findsNWidgets(2));
  });

  testWidgets('登録しているトークンが Slack に受け付けられなければ、変えるよう知らせる', (tester) async {
    app.answerIntegration(
      const SlackIntegration(registered: true, check: unauthenticated),
    );
    await app.pump(tester, page);

    expect(find.text('トークンが無効です。新しいトークンに変更してください。'), findsOneWidget);
    expect(find.text('権限'), findsNothing);
    expect(find.text('トークンを変更'), findsOneWidget);
    expect(find.text('登録を解除'), findsOneWidget);
  });

  testWidgets('読み込めなければ、そう知らせる', (tester) async {
    when(() => app.mockApi.apiV1GroupsGroupIdSlackIntegrationGet(groupId: 'g1'))
        .thenAnswer((_) async => response(502));
    await app.pump(tester, page);

    expect(find.text('Slack の設定を読み込めませんでした。'), findsOneWidget);
  });

  testWidgets('タブに戻ってきたら、権限を確かめ直す', (tester) async {
    app.answerIntegration(
      SlackIntegration(registered: true, check: slackCheck(teamRead: false)),
    );
    await app.pump(tester, page);
    final reread = Completer<chopper.Response<SlackIntegration>>();
    when(() => app.mockApi.apiV1GroupsGroupIdSlackIntegrationGet(groupId: 'g1'))
        .thenAnswer((_) => reread.future);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();

    // 確かめている間も、ワークスペースと開いた権限の一覧は出したままにする
    expect(find.text('さくら小学校'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsWidgets);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('chat:write  必須', findRichText: true), findsOneWidget);

    reread.complete(
      response(200, SlackIntegration(registered: true, check: slackCheck())),
    );
    await tester.pumpAndSettle();

    // すべてそろったので、たたむ
    expect(find.byIcon(Symbols.check_circle), findsOneWidget);
    expect(find.text('chat:write  必須', findRichText: true), findsNothing);
  });

  testWidgets('登録を解除すると、解除してから設定を読み直す', (tester) async {
    app.answerIntegration(
      SlackIntegration(registered: true, check: slackCheck()),
    );
    when(
      () => app.mockApi.apiV1GroupsGroupIdSlackIntegrationDelete(groupId: 'g1'),
    ).thenAnswer((_) async {
      app.answerIntegration(const SlackIntegration(registered: false));
      return response(204);
    });
    await app.pump(tester, page);

    await tester.tap(find.text('登録を解除'));
    await tester.pumpAndSettle();
    expect(find.text('Slack app の登録を解除しますか？'), findsOneWidget);

    await tester.tap(find.text('解除する'));
    await tester.pumpAndSettle();

    verify(
      () => app.mockApi.apiV1GroupsGroupIdSlackIntegrationDelete(groupId: 'g1'),
    ).called(1);
    expect(find.text('未登録'), findsOneWidget);
  });

  testWidgets('解除できなければ、そう知らせる', (tester) async {
    app.answerIntegration(
      SlackIntegration(registered: true, check: slackCheck()),
    );
    when(
      () => app.mockApi.apiV1GroupsGroupIdSlackIntegrationDelete(groupId: 'g1'),
    ).thenAnswer((_) async => response(409));
    await app.pump(tester, page);

    await tester.tap(find.text('登録を解除'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('解除する'));
    await tester.pumpAndSettle();

    expect(find.text('登録を解除できませんでした。'), findsOneWidget);
    expect(find.text('さくら小学校'), findsOneWidget);
  });

  group('通知', () {
    setUpAll(() => registerFallbackValue(const GroupPatchJson()));

    void answerPatch(int status) => when(
      () => app.mockApi.apiV1GroupsIdPatch(
        id: 'g1',
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async => response<Group>(status));

    SwitchListTile switchOf(WidgetTester tester, String title) => tester
        .widget<SwitchListTile>(find.widgetWithText(SwitchListTile, title));

    testWidgets('登録していなければ、スイッチは切れたまま変えられない', (tester) async {
      await app.pump(tester, page);

      expect(switchOf(tester, '日直を通知する').value, isFalse);
      expect(switchOf(tester, '日直を通知する').onChanged, isNull);
      expect(switchOf(tester, '当日のイベントを通知する').onChanged, isNull);
      expect(find.text('未設定'), findsOneWidget);
    });

    testWidgets('登録していれば、グループの設定どおりにスイッチを出す', (tester) async {
      app.answerIntegration(
        SlackIntegration(registered: true, check: slackCheck()),
      );
      app.answerGroup(slackGroup(daydutyNotificationEnabled: false));
      await app.pump(tester, page);

      expect(switchOf(tester, '日直を通知する').value, isFalse);
      expect(switchOf(tester, '当日のイベントを通知する').value, isTrue);
    });

    testWidgets('スイッチを切ると保存する', (tester) async {
      app.answerIntegration(
        SlackIntegration(registered: true, check: slackCheck()),
      );
      answerPatch(200);
      await app.pump(tester, page);

      await tester.tap(find.text('日直を通知する'));
      await tester.pumpAndSettle();

      verify(
        () => app.mockApi.apiV1GroupsIdPatch(
          id: 'g1',
          body: const GroupPatchJson(daydutyNotificationEnabled: false),
        ),
      ).called(1);
    });

    testWidgets('保存を待つ間も、スイッチは押せ、送り先の行は押した向きに合わせる', (tester) async {
      app.answerIntegration(
        SlackIntegration(registered: true, check: slackCheck()),
      );
      final saved = Completer<chopper.Response<Group>>();
      when(
        () => app.mockApi.apiV1GroupsIdPatch(
          id: 'g1',
          body: any(named: 'body'),
        ),
      ).thenAnswer((_) => saved.future);
      await app.pump(tester, page);
      await tester.ensureVisible(find.text('送り先のチャンネル'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('当日のイベントを通知する'));
      await tester.pump();

      expect(switchOf(tester, '当日のイベントを通知する').value, isFalse);
      expect(switchOf(tester, '当日のイベントを通知する').onChanged, isNotNull);
      expect(
        tester
            .widget<ListTile>(find.widgetWithText(ListTile, '送り先のチャンネル'))
            .enabled,
        isFalse,
      );

      saved.complete(response<Group>(200));
      await tester.pumpAndSettle();
    });

    testWidgets('保存できなければ、そう知らせて元に戻す', (tester) async {
      app.answerIntegration(
        SlackIntegration(registered: true, check: slackCheck()),
      );
      answerPatch(500);
      await app.pump(tester, page);

      await tester.tap(find.text('日直を通知する'));
      await tester.pumpAndSettle();

      expect(find.text('設定を保存できませんでした。'), findsOneWidget);
      expect(switchOf(tester, '日直を通知する').value, isTrue);
    });

    testWidgets('チャンネルの一覧を読めれば、送り先をチャンネル名で出す', (tester) async {
      app.answerIntegration(
        SlackIntegration(registered: true, check: slackCheck()),
      );
      await app.pump(tester, page);

      expect(find.text('送り先のチャンネル'), findsOneWidget);
      expect(find.text('# general'), findsOneWidget);
    });

    testWidgets('channels:read が無ければ、送り先を ID で出す', (tester) async {
      app.answerIntegration(
        SlackIntegration(
          registered: true,
          check: slackCheck(channelsRead: false),
        ),
      );
      await app.pump(tester, page);

      expect(find.text('C0GENERAL'), findsOneWidget);
    });

    testWidgets('イベントの通知を切っていれば、送り先は変えられない', (tester) async {
      app.answerIntegration(
        SlackIntegration(registered: true, check: slackCheck()),
      );
      app.answerGroup(slackGroup(eventNotificationEnabled: false));
      await app.pump(tester, page);

      final change = tester.widget<TextButton>(
        find.widgetWithText(TextButton, '変更'),
      );
      expect(change.onPressed, isNull);
    });

    testWidgets('送り先の「変更」で、チャンネルを選ぶ画面へ進む', (tester) async {
      app.answerIntegration(
        SlackIntegration(registered: true, check: slackCheck()),
      );
      await app.pump(tester, page);

      await tester.ensureVisible(find.widgetWithText(TextButton, '変更'));
      await tester.tap(find.widgetWithText(TextButton, '変更'));
      await tester.pumpAndSettle();

      expect(app.location, '$page/channel');
      expect(find.widgetWithText(FilledButton, '保存'), findsOneWidget);
    });

    testWidgets('グループを読み込めなければ、通知の設定を読み込めなかったと知らせる', (tester) async {
      when(() => app.mockApi.apiV1GroupsIdGet(id: 'g1'))
          .thenAnswer((_) async => response<Group>(500));
      await app.pump(tester, page);

      expect(find.text('通知の設定を読み込めませんでした。'), findsNWidgets(2));
    });

    testWidgets('イベントの通知が入っていて送り先が未設定なら、送られないことを知らせる', (tester) async {
      app.answerIntegration(
        SlackIntegration(registered: true, check: slackCheck()),
      );
      app.answerGroup(slackGroup(slackEventChannelId: ''));
      await app.pump(tester, page);

      expect(find.text('通知には送り先が必要です。'), findsOneWidget);
      expect(find.text('未設定'), findsOneWidget);
    });

    testWidgets('イベントの通知が切れていれば、送り先が未設定でも知らせない', (tester) async {
      app.answerIntegration(
        SlackIntegration(registered: true, check: slackCheck()),
      );
      app.answerGroup(
        slackGroup(slackEventChannelId: '', eventNotificationEnabled: false),
      );
      await app.pump(tester, page);

      expect(find.text('通知には送り先が必要です。'), findsNothing);
      expect(find.text('未設定'), findsOneWidget);
    });

    testWidgets('連携を読み込めなくても、保存した送り先を出す', (tester) async {
      when(
        () => app.mockApi.apiV1GroupsGroupIdSlackIntegrationGet(groupId: 'g1'),
      ).thenAnswer((_) async => response(502));
      await app.pump(tester, page);

      expect(find.text('C0GENERAL'), findsOneWidget);
      expect(find.text('未設定'), findsNothing);
    });

    testWidgets('保存の後に読み直せなくても、スイッチはまた押せる', (tester) async {
      app.answerIntegration(
        SlackIntegration(registered: true, check: slackCheck()),
      );
      answerPatch(200);
      await app.pump(tester, page);
      when(() => app.mockApi.apiV1GroupsIdGet(id: 'g1'))
          .thenAnswer((_) async => response<Group>(500));

      await tester.tap(find.text('日直を通知する'));
      await tester.pumpAndSettle();

      expect(switchOf(tester, '日直を通知する').onChanged, isNotNull);
    });

    testWidgets('送り先に Slack app が入っていなければ、追加するよう知らせる', (tester) async {
      app.answerIntegration(
        SlackIntegration(registered: true, check: slackCheck()),
      );
      app.answerGroup(slackGroup(slackEventChannelId: 'C0RANDOM'));
      await app.pump(tester, page);

      expect(find.text('# random'), findsOneWidget);
      expect(find.text('チャンネルに Slack app の追加が必要です。'), findsOneWidget);
    });

    testWidgets('送り先がアーカイブか削除で一覧に無ければ、選び直すよう知らせる', (tester) async {
      app.answerIntegration(
        SlackIntegration(registered: true, check: slackCheck()),
      );
      app.answerGroup(slackGroup(slackEventChannelId: 'C0ARCHIVED'));
      await app.pump(tester, page);

      expect(find.text('C0ARCHIVED'), findsOneWidget);
      expect(find.text('チャンネルの選び直しが必要です。'), findsOneWidget);
    });

    testWidgets('一覧を読めないと分かったときは、一覧に無くても選び直すよう知らせない', (tester) async {
      app.answerIntegration(
        SlackIntegration(registered: true, check: slackCheck()),
      );
      app.answerGroup(slackGroup(slackEventChannelId: 'C0ARCHIVED'));
      app.answerChannels(const SlackChannels(listable: false, items: []));
      await app.pump(tester, page);

      expect(find.text('C0ARCHIVED'), findsOneWidget);
      expect(find.text('チャンネルの選び直しが必要です。'), findsNothing);
    });

    testWidgets('タブに戻ってきたら、送り先に Slack app が入ったかを確かめ直す', (tester) async {
      app.answerIntegration(
        SlackIntegration(registered: true, check: slackCheck()),
      );
      app.answerGroup(slackGroup(slackEventChannelId: 'C0RANDOM'));
      await app.pump(tester, page);
      app.answerChannels(
        const SlackChannels(
          listable: true,
          items: [SlackChannel(id: 'C0RANDOM', name: 'random', isMember: true)],
        ),
      );

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(find.text('チャンネルに Slack app の追加が必要です。'), findsNothing);
    });
  });
}
