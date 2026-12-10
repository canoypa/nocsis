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
}
