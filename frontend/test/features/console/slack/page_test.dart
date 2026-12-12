import 'dart:async';

import 'package:chopper/chopper.dart' as chopper;
import 'package:flutter_test/flutter_test.dart';
import 'package:nocsis/components/notice_text.dart';
import 'package:nocsis/components/problem_notice.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/generated/api_client/api.enums.swagger.dart';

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

    expect(
      find.widgetWithText(NoticeText, unexpectedProblemMessage),
      findsOneWidget,
    );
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

  testWidgets('解除できなければ、ダイアログを閉じずに見出しの直下に知らせる', (tester) async {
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

    expect(find.text('Slack app の登録を解除しますか？'), findsOneWidget);
    expect(find.text(unexpectedProblemMessage), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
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

      expect(find.text(unexpectedProblemMessage), findsOneWidget);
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

      expect(
        find.widgetWithText(NoticeText, unexpectedProblemMessage),
        findsNWidgets(2),
      );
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

    testWidgets('送り先が一覧に無ければ、チャンネル ID を出す', (tester) async {
      app.answerIntegration(
        SlackIntegration(registered: true, check: slackCheck()),
      );
      app.answerGroup(slackGroup(slackEventChannelId: 'C0ARCHIVED'));
      await app.pump(tester, page);

      expect(find.text('C0ARCHIVED'), findsOneWidget);
    });
  });

  group('送った結果', () {
    final date = DateTime(DateTime.now().year, 12, 11);

    SlackNotificationResults$Dayduty dayduty(
      List<String?> names, {
      SlackSendFailureReason reason = SlackSendFailureReason.cannotDm,
    }) => SlackNotificationResults$Dayduty(
      date: date,
      failed: true,
      reason: reason,
      failedMembers: [
        for (final (i, name) in names.indexed)
          SlackNotificationResults$Dayduty$FailedMembers$Item(
            id: 'm$i',
            name: name,
          ),
      ],
    );

    SlackNotificationResults$Events events(
      SlackSendFailureReason reason, {
      String channelId = 'C0GENERAL',
    }) => SlackNotificationResults$Events(
      date: date,
      failed: true,
      reason: reason,
      channelId: channelId,
    );

    setUp(
      () => app.answerIntegration(
        SlackIntegration(registered: true, check: slackCheck()),
      ),
    );

    for (final (reason, message) in [
      (
        SlackSendFailureReason.notInChannel,
        '12月11日の通知を送信できませんでした。Slack app がチャンネルに入っていません。',
      ),
      (
        SlackSendFailureReason.archived,
        '12月11日の通知を送信できませんでした。チャンネルがアーカイブされています。',
      ),
      (
        SlackSendFailureReason.restricted,
        '12月11日の通知を送信できませんでした。チャンネルに投稿できる人が限られています。',
      ),
      (SlackSendFailureReason.unknown, '12月11日の通知を送信できませんでした。'),
    ]) {
      testWidgets('イベントの通知を送れなかったら、知らせる (${reason.value})', (tester) async {
        app.answerResults(SlackNotificationResults(events: events(reason)));
        await app.pump(tester, page);

        expect(find.widgetWithText(ProblemNotice, message), findsOneWidget);
      });
    }

    for (final (names, message) in [
      (['テスト 一郎'], '12月11日の通知を、テスト 一郎さんに送信できませんでした。DM を送れません。'),
      (
        ['テスト 一郎', 'テスト 二郎', 'テスト 三郎'],
        '12月11日の通知を、テスト 一郎さんほか 2人に送信できませんでした。DM を送れません。',
      ),
      ([null, 'テスト 二郎'], '12月11日の通知を、テスト 二郎さんほか 1人に送信できませんでした。DM を送れません。'),
      (<String?>[null, null], '12月11日の通知を、2人に送信できませんでした。DM を送れません。'),
    ]) {
      testWidgets('日直の通知を送れなかった相手を、1人の名前と人数で知らせる ($names)', (tester) async {
        app.answerResults(SlackNotificationResults(dayduty: dayduty(names)));
        await app.pump(tester, page);

        expect(find.widgetWithText(ProblemNotice, message), findsOneWidget);
      });
    }

    testWidgets('日直の通知で、相手ごとに理由が違えば理由を書かない', (tester) async {
      app.answerResults(
        SlackNotificationResults(
          dayduty: dayduty([
            'テスト 一郎',
            'テスト 二郎',
          ], reason: SlackSendFailureReason.unknown),
        ),
      );
      await app.pump(tester, page);

      expect(
        find.widgetWithText(
          ProblemNotice,
          '12月11日の通知を、テスト 一郎さんほか 1人に送信できませんでした。',
        ),
        findsOneWidget,
      );
    });

    testWidgets('前の年に送れなかった結果なら、年も書く', (tester) async {
      final year = DateTime.now().year - 1;
      app.answerResults(
        SlackNotificationResults(
          events: SlackNotificationResults$Events(
            date: DateTime(year, 3, 5),
            failed: true,
            reason: SlackSendFailureReason.unknown,
            channelId: 'C0GENERAL',
          ),
        ),
      );
      await app.pump(tester, page);

      expect(
        find.widgetWithText(ProblemNotice, '$year年3月5日の通知を送信できませんでした。'),
        findsOneWidget,
      );
    });

    testWidgets('送れていれば知らせない', (tester) async {
      app.answerResults(
        SlackNotificationResults(
          dayduty: SlackNotificationResults$Dayduty(
            date: date,
            failed: false,
            failedMembers: const [],
          ),
          events: SlackNotificationResults$Events(
            date: date,
            failed: false,
            channelId: 'C0GENERAL',
          ),
        ),
      );
      await app.pump(tester, page);

      expect(find.byType(ProblemNotice), findsNothing);
    });

    testWidgets('通知を切っていれば知らせない', (tester) async {
      app.answerGroup(
        slackGroup(
          daydutyNotificationEnabled: false,
          eventNotificationEnabled: false,
        ),
      );
      app.answerResults(
        SlackNotificationResults(
          dayduty: dayduty(['テスト 一郎']),
          events: events(SlackSendFailureReason.archived),
        ),
      );
      await app.pump(tester, page);

      expect(find.byType(ProblemNotice), findsNothing);
    });

    testWidgets('送り先を替えていれば、前の送り先で送れなかったことは知らせない', (tester) async {
      app.answerResults(
        SlackNotificationResults(
          events: events(SlackSendFailureReason.archived, channelId: 'C0OLD'),
        ),
      );
      await app.pump(tester, page);

      expect(find.byType(ProblemNotice), findsNothing);
    });

    testWidgets('登録していなければ、前に送れなかったことは知らせない', (tester) async {
      app.answerIntegration(const SlackIntegration(registered: false));
      app.answerResults(
        SlackNotificationResults(
          dayduty: dayduty(['テスト 一郎']),
          events: events(SlackSendFailureReason.archived),
        ),
      );
      await app.pump(tester, page);

      expect(find.byType(ProblemNotice), findsNothing);
    });

    testWidgets('タブに戻ってきたら、送った結果を読み直す', (tester) async {
      app.answerResults(
        SlackNotificationResults(
          events: events(SlackSendFailureReason.notInChannel),
        ),
      );
      await app.pump(tester, page);
      // 管理者が Slack で Slack app をチャンネルに入れ、次の朝に送れた
      app.answerResults(
        SlackNotificationResults(
          events: SlackNotificationResults$Events(
            date: date,
            failed: false,
            channelId: 'C0GENERAL',
          ),
        ),
      );

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(find.byType(ProblemNotice), findsNothing);
    });
  });
}
