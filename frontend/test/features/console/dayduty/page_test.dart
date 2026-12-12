import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/notice_text.dart';
import 'package:nocsis/components/problem_notice.dart';

import 'test_app.dart';

void main() {
  late DaydutyTestApp app;

  setUp(() => app = DaydutyTestApp());
  tearDown(() => app.dispose());

  testWidgets('URL を開くと日直の画面に留まる', (tester) async {
    await app.pump(tester);

    expect(app.currentLocation, location);
    expect(find.text('予定'), findsOneWidget);
  });

  testWidgets('今日から14日分、日付ごとにその日の日直を出す', (tester) async {
    await app.pump(tester, size: const Size(1440, 2000));

    expect(find.text('12/11'), findsOneWidget);
    expect(find.text('12/24'), findsOneWidget);
    expect(find.text('12/25'), findsNothing);
    for (final name in students) {
      expect(find.text(name), findsOneWidget);
    }
  });

  testWidgets('1日に2人いれば、読点でつないで出す', (tester) async {
    app.answer(response(200, schedule(members: (day) => ['テスト 一郎', 'テスト 二郎'])));
    await app.pump(tester);

    expect(find.text('テスト 一郎、テスト 二郎'), findsWidgets);
  });

  testWidgets('生徒がいなければ、生徒の追加を頼む', (tester) async {
    app
      ..answer(response(200, schedule(members: (_) => [])))
      ..answerStudents([]);
    await app.pump(tester);

    expect(find.text('日直を決めるには、メンバーに生徒を追加してください。'), findsOneWidget);
    expect(find.text('12/11'), findsNothing);
  });

  testWidgets('生徒がいれば、日直のいない日ばかりでも日付を出す', (tester) async {
    app.answer(response(200, schedule(members: (_) => [])));
    await app.pump(tester);

    expect(find.text('日直を決めるには、メンバーに生徒を追加してください。'), findsNothing);
    expect(find.text('12/11'), findsOneWidget);
  });

  testWidgets('読み込めなければ、そう知らせる', (tester) async {
    app.answer(response(500));
    await app.pump(tester);

    expect(
      find.widgetWithText(NoticeText, unexpectedProblemMessage),
      findsOneWidget,
    );
    expect(find.text('12/11'), findsNothing);
  });
}
