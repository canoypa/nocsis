import 'package:flutter_test/flutter_test.dart';
import 'package:nocsis/components/problem_notice.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocsis/generated/api_client/api.enums.swagger.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';

import '../test_app.dart';

void main() {
  late SlackTestApp app;

  setUpAll(() => registerFallbackValue(const SlackBotTokenJson(token: '')));
  setUp(() => app = SlackTestApp());
  tearDown(() => app.dispose());

  const page = '/groups/g1/console/slack/token';
  const token = 'xoxb-1234-5678-abcdef';

  void answerCheck(Future<dynamic> Function() answer) => when(
    () => app.mockApi.apiV1GroupsGroupIdSlackIntegrationCheckPost(
      groupId: 'g1',
      body: any(named: 'body'),
    ),
  ).thenAnswer((_) async => await answer());

  FilledButton save(WidgetTester tester) =>
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, '保存'));

  Future<void> paste(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.pumpAndSettle(const Duration(milliseconds: 500));
  }

  testWidgets('貼ったトークンを Slack に問い合わせ、必須の権限があれば保存できる', (tester) async {
    answerCheck(() async => response(200, slackCheck(teamRead: false)));
    await app.pump(tester, page);
    expect(save(tester).onPressed, isNull);

    await paste(tester, token);

    verify(
      () => app.mockApi.apiV1GroupsGroupIdSlackIntegrationCheckPost(
        groupId: 'g1',
        body: const SlackBotTokenJson(token: token),
      ),
    ).called(1);
    expect(save(tester).onPressed, isNotNull);
  });

  testWidgets('打っている間は、手が止まるまで問い合わせない', (tester) async {
    answerCheck(() async => response(200, slackCheck()));
    await app.pump(tester, page);

    await tester.enterText(find.byType(TextField), 'xoxb-1');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.enterText(find.byType(TextField), token);
    await tester.pumpAndSettle(const Duration(milliseconds: 500));

    verify(
      () => app.mockApi.apiV1GroupsGroupIdSlackIntegrationCheckPost(
        groupId: 'g1',
        body: const SlackBotTokenJson(token: token),
      ),
    ).called(1);
    verifyNever(
      () => app.mockApi.apiV1GroupsGroupIdSlackIntegrationCheckPost(
        groupId: 'g1',
        body: const SlackBotTokenJson(token: 'xoxb-1'),
      ),
    );
  });

  testWidgets('chat:write が無ければ、欄に知らせて保存させない', (tester) async {
    answerCheck(() async => response(200, slackCheck(chatWrite: false)));
    await app.pump(tester, page);

    await paste(tester, token);

    expect(find.text('必要な権限が不足しています。'), findsOneWidget);
    expect(save(tester).onPressed, isNull);
  });

  testWidgets('Slack が受け付けなければ、正しくないと知らせる', (tester) async {
    answerCheck(() async => response(200, unauthenticated));
    await app.pump(tester, page);

    await paste(tester, token);

    expect(find.text('トークンが正しくありません。'), findsOneWidget);
    expect(save(tester).onPressed, isNull);
  });

  testWidgets('ボットトークンの形でなければ、問い合わせずに正しくないと知らせる', (tester) async {
    await app.pump(tester, page);

    await paste(tester, 'xoxp-1234');

    expect(find.text('トークンが正しくありません。'), findsOneWidget);
    verifyNever(
      () => app.mockApi.apiV1GroupsGroupIdSlackIntegrationCheckPost(
        groupId: any(named: 'groupId'),
        body: any(named: 'body'),
      ),
    );
  });

  testWidgets('別のワークスペースのトークンなら、解除を通すよう知らせて保存させない', (tester) async {
    answerCheck(
      () async => failed<SlackTokenCheck>(409, slackCheck().toJson()),
    );
    await app.pump(tester, '$page?change=true');

    await paste(tester, token);

    expect(
      find.text('別のワークスペースのトークンです。ワークスペースを変えるには、先に今のトークンの登録を解除してください。'),
      findsOneWidget,
    );
    expect(save(tester).onPressed, isNull);
  });

  testWidgets('Slack に問い合わせられなければ、そう知らせる', (tester) async {
    answerCheck(() async => response<SlackTokenCheck>(502));
    await app.pump(tester, page);

    await paste(tester, token);

    expect(find.text(unexpectedProblemMessage), findsOneWidget);
    expect(save(tester).onPressed, isNull);
  });

  testWidgets('保存すると登録し、Slack 連携の画面へ戻って読み直す', (tester) async {
    answerCheck(() async => response(200, slackCheck()));
    when(
      () => app.mockApi.apiV1GroupsGroupIdSlackIntegrationPut(
        groupId: 'g1',
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async {
      app.answerIntegration(
        SlackIntegration(registered: true, check: slackCheck()),
      );
      return response(200, slackCheck());
    });
    await app.pump(tester, page);
    await paste(tester, token);

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    verify(
      () => app.mockApi.apiV1GroupsGroupIdSlackIntegrationPut(
        groupId: 'g1',
        body: const SlackBotTokenJson(token: token),
      ),
    ).called(1);
    expect(app.location, '/groups/g1/console/slack');
    expect(find.text('さくら小学校'), findsOneWidget);
  });

  testWidgets('トークンを替えると、前のトークンで送れなかった知らせを消す', (tester) async {
    app.answerIntegration(
      SlackIntegration(registered: true, check: slackCheck()),
    );
    app.answerResults(
      SlackNotificationResults(
        events: SlackNotificationResults$Events(
          date: DateTime(DateTime.now().year, 12, 11),
          failed: true,
          reason: SlackSendFailureReason.notInChannel,
          channelId: 'C0GENERAL',
        ),
      ),
    );
    answerCheck(() async => response(200, slackCheck()));
    when(
      () => app.mockApi.apiV1GroupsGroupIdSlackIntegrationPut(
        groupId: 'g1',
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async {
      // backend は登録し直すと、送った結果を消す
      app.answerResults(const SlackNotificationResults());
      return response(200, slackCheck());
    });
    await app.pump(tester, page);
    await paste(tester, token);

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(app.location, '/groups/g1/console/slack');
    expect(find.textContaining('送信できませんでした'), findsNothing);
  });

  testWidgets('保存のときに別のワークスペースと分かれば、欄に知らせて残る', (tester) async {
    answerCheck(() async => response(200, slackCheck()));
    when(
      () => app.mockApi.apiV1GroupsGroupIdSlackIntegrationPut(
        groupId: 'g1',
        body: any(named: 'body'),
      ),
    ).thenAnswer(
      (_) async => failed<SlackTokenCheck>(409, slackCheck().toJson()),
    );
    await app.pump(tester, page);
    await paste(tester, token);

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(app.location, page);
    expect(
      find.text('別のワークスペースのトークンです。ワークスペースを変えるには、先に今のトークンの登録を解除してください。'),
      findsOneWidget,
    );
  });

  testWidgets('保存できなければ、見出しの直下に知らせ、画面に留まる', (tester) async {
    answerCheck(() async => response(200, slackCheck()));
    when(
      () => app.mockApi.apiV1GroupsGroupIdSlackIntegrationPut(
        groupId: 'g1',
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async => response<SlackTokenCheck>(500));
    await app.pump(tester, page);
    await paste(tester, token);

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(app.location, page);
    expect(find.text(unexpectedProblemMessage), findsOneWidget);
  });

  testWidgets('トークンは伏せて表示し、切り替えられる', (tester) async {
    await app.pump(tester, page);

    TextField field() => tester.widget<TextField>(find.byType(TextField));
    expect(field().obscureText, isTrue);

    await tester.tap(find.byTooltip('トークンを表示'));
    await tester.pump();

    expect(field().obscureText, isFalse);
  });
}
