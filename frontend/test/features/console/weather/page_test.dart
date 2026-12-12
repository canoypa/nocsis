import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nocsis/components/notice_text.dart';
import 'package:nocsis/components/problem_notice.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';

import '../../../helpers/fake_backend.dart';
import 'test_app.dart';

void main() {
  late WeatherTestApp app;

  setUpAll(() => registerFallbackValue(const GroupPatchJson()));
  setUp(() => app = WeatherTestApp());
  tearDown(() => app.dispose());

  // 都道府県のメニューの行も MenuItemButton なので、市区町村の候補の一覧の中だけを数える
  Finder options() => find.descendant(
    of: find.byType(ListView),
    matching: find.byType(MenuItemButton),
  );
  FocusNode editableFocus(WidgetTester tester, Finder field) => tester
      .widget<EditableText>(
        find.descendant(of: field, matching: find.byType(EditableText)),
      )
      .focusNode;
  FilledButton save(WidgetTester tester) =>
      tester.widget<FilledButton>(find.byType(FilledButton));

  testWidgets('開くと、保存されている都道府県と市区町村を欄に出し、変えるまでは保存できない', (tester) async {
    await app.pump(tester);

    expect(app.location, '/groups/g1/console/weather');
    expect(find.widgetWithText(TextField, '東京都'), findsOneWidget);
    expect(find.widgetWithText(TextField, '千代田区'), findsOneWidget);
    expect(save(tester).onPressed, isNull);
  });

  testWidgets('欄に入ると文字を全部選び、打てば置き換わる', (tester) async {
    await app.pump(tester);

    for (final (finder, text) in [
      (field('市区町村'), '千代田区'),
      (prefectureField(), '東京都'),
    ]) {
      await tester.tap(finder);
      await tester.pumpAndSettle();
      final controller = tester.widget<TextField>(finder).controller!;
      expect(
        controller.selection,
        TextSelection(baseOffset: 0, extentOffset: text.length),
      );
    }
  });

  testWidgets('開いたときに入っている都道府県で、市区町村の候補を絞る', (tester) async {
    await app.pump(tester);

    await tester.tap(field('市区町村'));
    await tester.pumpAndSettle();

    expect(options(), findsNWidgets(2));
    expect(find.widgetWithText(MenuItemButton, '千代田区'), findsOneWidget);
    expect(find.widgetWithText(MenuItemButton, '府中市'), findsOneWidget);
  });

  testWidgets('都道府県を消すと、何も打たなくても全国の市区町村を候補に出す', (tester) async {
    await app.pump(tester);

    await clearPrefecture(tester);
    await tester.tap(field('市区町村'));
    await tester.pumpAndSettle();

    for (final label in ['札幌市', '府中市 (東京都)', '府中市 (広島県)', '府中町']) {
      expect(find.widgetWithText(MenuItemButton, label), findsOneWidget);
    }
  });

  testWidgets('打った文字で絞り込み、同じ名前があるものだけ都道府県を添える', (tester) async {
    await app.pump(tester);
    await clearPrefecture(tester);

    await typeMunicipality(tester, '府中');

    expect(options(), findsNWidgets(3));
    expect(find.widgetWithText(MenuItemButton, '府中市 (東京都)'), findsOneWidget);
    expect(find.widgetWithText(MenuItemButton, '府中市 (広島県)'), findsOneWidget);
    expect(find.widgetWithText(MenuItemButton, '府中町'), findsOneWidget);
  });

  testWidgets('市区町村を選ぶと、欄には名前だけを出し、都道府県を埋める', (tester) async {
    await app.pump(tester);
    await clearPrefecture(tester);

    await typeMunicipality(tester, '府中');
    await tester.tap(find.widgetWithText(MenuItemButton, '府中市 (広島県)'));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(TextField, '府中市'), findsOneWidget);
    expect(find.widgetWithText(TextField, '広島県'), findsOneWidget);
    expect(save(tester).onPressed, isNotNull);
  });

  testWidgets('選んだ後に欄へ戻ると、選び直せるようにその都道府県の候補を全部出す', (tester) async {
    await app.pump(tester);
    await clearPrefecture(tester);

    await typeMunicipality(tester, '府中');
    await tester.tap(find.widgetWithText(MenuItemButton, '府中町'));
    await tester.pumpAndSettle();
    expect(options(), findsNothing);

    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.tap(field('市区町村'));
    await tester.pumpAndSettle();

    // 府中町を選ぶと都道府県が広島県で埋まる
    expect(options(), findsNWidgets(2));
  });

  testWidgets('矢印キーで候補を動かし、Enter で選べる', (tester) async {
    await app.pump(tester);
    await clearPrefecture(tester);

    await typeMunicipality(tester, '府中');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(find.widgetWithText(TextField, '府中市'), findsOneWidget);
    expect(find.widgetWithText(TextField, '広島県'), findsOneWidget);
    expect(options(), findsNothing);
  });

  testWidgets('IME で変換を確定した後も、矢印キーと Enter で選べる', (tester) async {
    await app.pump(tester);
    await clearPrefecture(tester);

    await tester.tap(field('市区町村'));
    await tester.pumpAndSettle();
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '府中',
        selection: TextSelection.collapsed(offset: 2),
        composing: TextRange(start: 0, end: 2),
      ),
    );
    await tester.pumpAndSettle();
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '府中',
        selection: TextSelection.collapsed(offset: 2),
      ),
    );
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(find.widgetWithText(TextField, '府中市'), findsOneWidget);
    expect(find.widgetWithText(TextField, '広島県'), findsOneWidget);
  });

  testWidgets('キーボードが出ていても、候補を見えるところに2行以上出す', (tester) async {
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetViewInsets);
    await app.pump(tester, size: const Size(412, 915));

    await tester.tap(field('市区町村'));
    await tester.pumpAndSettle();

    final list = find.ancestor(
      of: options().first,
      matching: find.byType(ListView),
    );
    final rect = tester.getRect(list);
    expect(rect.top, greaterThanOrEqualTo(0));
    expect(rect.bottom, lessThanOrEqualTo(915 - 300));
    expect(rect.height, greaterThanOrEqualTo(112));
  });

  testWidgets('選んだ後に欄へ戻って Enter を押しても、選んでいる市区町村のまま', (tester) async {
    await app.pump(tester);

    await tester.tap(field('市区町村'));
    await tester.pumpAndSettle();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(find.widgetWithText(TextField, '千代田区'), findsOneWidget);
    expect(find.widgetWithText(TextField, '東京都'), findsOneWidget);
    expect(save(tester).onPressed, isNull);
  });

  testWidgets('都道府県を消すと、市区町村も消して、全国から選べるようにする', (tester) async {
    await app.pump(tester);

    await tester.tap(prefectureField());
    await tester.pumpAndSettle();
    await tester.enterText(prefectureField(), '');
    await tester.pumpAndSettle();

    expect(find.widgetWithText(TextField, '千代田区'), findsNothing);
    expect(save(tester).onPressed, isNull);
  });

  testWidgets('都道府県を合わない文字にして Enter を押しても、選んでいる市区町村は残す', (tester) async {
    await app.pump(tester);

    await tester.tap(prefectureField());
    await tester.pumpAndSettle();
    await tester.enterText(prefectureField(), '広嶋');
    await tester.pumpAndSettle();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(find.widgetWithText(TextField, '千代田区'), findsOneWidget);
  });

  testWidgets('都道府県を消して離れると、市区町村を全国から選べるように戻す', (tester) async {
    await app.pump(tester);

    await tester.tap(prefectureField());
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(MenuItemButton, '広島県').last);
    await tester.pumpAndSettle();
    await tester.tap(prefectureField());
    await tester.pumpAndSettle();
    await tester.enterText(prefectureField(), '');
    await tester.pumpAndSettle();
    // 欄の外を押してメニューを閉じ、欄から離れる
    await tester.tap(find.text('気象データを取得する地点'));
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.tap(field('市区町村'));
    await tester.pumpAndSettle();

    expect(options(), findsNWidgets(municipalities.length));
  });

  testWidgets('候補から選ばずに打っただけの文字は、保存できない', (tester) async {
    await app.pump(tester);
    await clearPrefecture(tester);

    await typeMunicipality(tester, '府中');
    await tester.tap(find.widgetWithText(MenuItemButton, '府中町'));
    await tester.pumpAndSettle();
    await tester.enterText(field('市区町村'), '府中町あ');
    await tester.pumpAndSettle();

    expect(save(tester).onPressed, isNull);
  });

  testWidgets('都道府県の候補を押している間に画面が組み立て直されても、押した候補を選ぶ', (tester) async {
    await app.pump(tester);

    await tester.tap(prefectureField());
    await tester.pumpAndSettle();
    final gesture = await tester.startGesture(
      tester.getCenter(find.widgetWithText(MenuItemButton, '広島県').last),
    );
    await tester.pump();
    // Web では候補を押した瞬間に欄からフォーカスが外れ、その変化で欄を含む部分が組み立て直されることがある
    tester
        .element(
          find.ancestor(
            of: find.byType(DropdownMenu<String>),
            matching: find.byWidgetPredicate(
              (w) => w.runtimeType.toString() == '_WeatherPointForm',
            ),
          ),
        )
        .markNeedsBuild();
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(tester.widget<TextField>(prefectureField()).controller!.text, '広島県');
  });

  // Web では欄の外を押すと押した時点で欄から外れ、スマホではキーボードが閉じて画面の高さが変わり、
  // メニューが閉じて押した候補が選ばれない
  testWidgets('都道府県のメニューの候補を押している間も、欄から外れない', (tester) async {
    await app.pump(tester);

    await tester.tap(prefectureField());
    await tester.pumpAndSettle();
    final gesture = await tester.startGesture(
      tester.getCenter(find.widgetWithText(MenuItemButton, '広島県').last),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();

    expect(editableFocus(tester, prefectureField()).hasFocus, isTrue);
    await gesture.up();
    await tester.pumpAndSettle();

    expect(tester.widget<TextField>(prefectureField()).controller!.text, '広島県');
  });

  testWidgets('都道府県のメニューが閉じていれば、欄の外を押すと欄から外れる', (tester) async {
    await app.pump(tester);

    await tester.tap(prefectureField());
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('気象データを取得する地点')),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();

    expect(editableFocus(tester, prefectureField()).hasFocus, isFalse);
    await gesture.up();
  });

  testWidgets('都道府県をメニューで選ぶと、市区町村の候補をその都道府県だけにする', (tester) async {
    await app.pump(tester);

    await tester.tap(prefectureField());
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(MenuItemButton, '広島県').last);
    await tester.pumpAndSettle();

    // 東京都の千代田区は広島県にないので、選んでいた市区町村を外す
    expect(find.widgetWithText(TextField, '千代田区'), findsNothing);
    expect(save(tester).onPressed, isNull);

    await tester.tap(field('市区町村'));
    await tester.pumpAndSettle();
    expect(options(), findsNWidgets(2));
    expect(find.widgetWithText(MenuItemButton, '府中市'), findsOneWidget);
    expect(find.widgetWithText(MenuItemButton, '府中町'), findsOneWidget);
  });

  testWidgets('保存すると、選んだ市区町村のコードだけを送り、保存したと出す', (tester) async {
    Object? sentJson;
    // 送る JSON は生成コードが作るので、本物のクライアントを通して確かめる
    final backend = fakeBackend({
      '/api/v1/groups/g1': groupWith(municipalities[3]).toJson(),
    }, onRequest: (request) => sentJson = jsonDecode(request.body));
    when(
      () => app.mockApi.apiV1GroupsIdPatch(
        id: 'g1',
        body: any(named: 'body'),
      ),
    ).thenAnswer((invocation) async {
      app.answerGroup(municipalities[3]);
      return backend.apiV1GroupsIdPatch(
        id: 'g1',
        body: invocation.namedArguments[#body] as GroupPatchJson,
      );
    });
    await app.pump(tester);
    await clearPrefecture(tester);

    await typeMunicipality(tester, '府中');
    await tester.tap(find.widgetWithText(MenuItemButton, '府中市 (広島県)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(sentJson, {'weather_municipality_code': '342084'});
    expect(find.text('天気の地点を保存しました。'), findsOneWidget);
    // SnackBar が消えても分かるよう、押したボタンでも知らせる
    expect(find.widgetWithText(FilledButton, '保存しました'), findsOneWidget);
    expect(save(tester).onPressed, isNull);
  });

  testWidgets('保存できなかったら、見出しの直下に知らせ、選んだまま元のボタンで送り直せる', (tester) async {
    when(
      () => app.mockApi.apiV1GroupsIdPatch(
        id: 'g1',
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) async => response(500));
    await app.pump(tester);
    await clearPrefecture(tester);

    await typeMunicipality(tester, '札幌');
    await tester.tap(find.widgetWithText(MenuItemButton, '札幌市'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(find.text(unexpectedProblemMessage), findsOneWidget);
    expect(find.text('再試行'), findsNothing);
    expect(find.widgetWithText(TextField, '札幌市'), findsOneWidget);
    expect(save(tester).onPressed, isNotNull);
  });

  testWidgets('市区町村の一覧を読めなかったら、そう知らせる', (tester) async {
    when(() => app.mockApi.apiV1MunicipalitiesGet())
        .thenAnswer((_) async => response(500));
    await app.pump(tester);

    expect(
      find.widgetWithText(NoticeText, unexpectedProblemMessage),
      findsOneWidget,
    );
  });
}
