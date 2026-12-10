import 'dart:async';

import 'package:chopper/chopper.dart' as chopper;
import 'package:flutter/gestures.dart';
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

  Finder field() => find.byType(DropdownMenu<String>);

  Future<void> choose(WidgetTester tester, String name) async {
    await tester.tap(field());
    await tester.pumpAndSettle();
    await tester.tap(find.text(name).last);
    await tester.pumpAndSettle();
  }

  String text(WidgetTester tester) => tester
      .widget<TextField>(
        find.descendant(of: field(), matching: find.byType(TextField)),
      )
      .controller!
      .text;

  FilledButton save(WidgetTester tester) =>
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, '保存'));

  testWidgets('今の送り先を選んだ形で出し、変えるまでは保存できない', (tester) async {
    await app.pump(tester, page);

    expect(app.location, page);
    expect(text(tester), 'general');
    expect(save(tester).onPressed, isNull);
  });

  testWidgets('Slack app が入っていないチャンネルは、選べるが保存できない', (tester) async {
    await app.pump(tester, page);

    await choose(tester, 'random');

    expect(find.text('チャンネルに Slack app の追加が必要です。'), findsOneWidget);
    expect(save(tester).onPressed, isNull);

    await choose(tester, '行事');

    expect(find.text('チャンネルに Slack app の追加が必要です。'), findsNothing);
    expect(save(tester).onPressed, isNotNull);
  });

  testWidgets('続けて選び直せる。候補を押している途中で欄からフォーカスが外れても選べる', (tester) async {
    await app.pump(tester, page);
    await choose(tester, 'random');

    await tester.tap(field());
    await tester.pumpAndSettle();
    // Web では候補を押した時点で欄からフォーカスが外れ、離すのはその後になる
    final press = await tester.startGesture(
      tester.getCenter(find.text('行事').last),
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    await press.up();
    await tester.pumpAndSettle();

    expect(text(tester), '行事');
  });

  bool focused(WidgetTester tester) => tester
      .widget<EditableText>(
        find.descendant(of: field(), matching: find.byType(EditableText)),
      )
      .focusNode
      .hasFocus;

  testWidgets('メニューが開いている間は、候補を押しても欄から入力が外れない', (tester) async {
    await app.pump(tester, page);
    await tester.tap(field());
    await tester.pumpAndSettle();
    expect(focused(tester), isTrue);

    // 欄の外を押すと入力を外すのは、Web のタッチとマウス。テストの環境ではマウスで確かめる
    final press = await tester.startGesture(
      tester.getCenter(find.text('行事').last),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect(focused(tester), isTrue);
    await press.up();
    await tester.pumpAndSettle();

    expect(text(tester), '行事');
  });

  testWidgets('メニューが閉じていれば、欄の外を押すと欄から入力が外れる', (tester) async {
    await app.pump(tester, page);
    await choose(tester, 'random');
    expect(focused(tester), isTrue);

    await tester.tapAt(
      tester.getCenter(find.text('送り先のチャンネル')),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();

    expect(focused(tester), isFalse);
  });

  testWidgets('選んで保存すると、Slack 連携の画面へ戻る', (tester) async {
    answerPatch(200);
    await app.pump(tester, page);

    await choose(tester, '行事');
    await tester.tap(find.text('保存'));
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

    await choose(tester, '行事');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(app.location, page);
    expect(find.text('送り先のチャンネルを保存できませんでした。'), findsOneWidget);
    expect(save(tester).onPressed, isNotNull);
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

    expect(find.widgetWithText(TextField, 'チャンネル ID'), findsOneWidget);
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

  testWidgets('一覧を読み込めなくても、チャンネル ID を入れて保存できる', (tester) async {
    when(() => app.mockApi.apiV1GroupsGroupIdSlackChannelsGet(groupId: 'g1'))
        .thenAnswer((_) async => response<SlackChannels>(502));
    answerPatch(200);
    await app.pump(tester, page);

    expect(find.text('チャンネルの一覧を読み込めませんでした。'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'C0NEW');
    await tester.pump();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    verify(
      () => app.mockApi.apiV1GroupsIdPatch(
        id: 'g1',
        body: const GroupPatchJson(slackEventChannelId: 'C0NEW'),
      ),
    ).called(1);
  });

  testWidgets('一覧を読めないと分かれば、チャンネル ID を入れてもらう', (tester) async {
    app.answerChannels(const SlackChannels(listable: false, items: []));
    await app.pump(tester, page);

    expect(find.widgetWithText(TextField, 'チャンネル ID'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'C0GENERAL'), findsOneWidget);
  });

  testWidgets('連携を読み込むまでは、欄の形だけ出して保存させない', (tester) async {
    when(
      () => app.mockApi.apiV1GroupsGroupIdSlackIntegrationGet(groupId: 'g1'),
    ).thenAnswer((_) => Completer<chopper.Response<SlackIntegration>>().future);
    await app.pump(tester, page, settle: false);
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(TextField), findsNothing);
    expect(find.byType(DropdownMenu<String>), findsNothing);
    expect(save(tester).onPressed, isNull);
  });
}
