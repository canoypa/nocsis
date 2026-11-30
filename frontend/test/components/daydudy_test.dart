import 'package:chopper/chopper.dart' as chopper;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocsis/components/daydudy.dart';
import 'package:nocsis/components/daydudy_rotation.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/current_group_id.dart';

import '../helpers/mock_api_client.dart';

void main() {
  Future<void> pumpDaydudy(WidgetTester tester, Dayduty dayduty) async {
    final mockApi = MockApi();
    when(
      () => mockApi.apiV1GroupsGroupIdDaydutyGet(
        groupId: 'g1',
        date: any(named: 'date'),
      ),
    ).thenAnswer(
      (_) async => chopper.Response(http.Response('', 200), dayduty),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWith((ref) async => mockApi),
          currentGroupIdProvider.overrideWithValue('g1'),
        ],
        child: MaterialApp(
          home: ScreenUtilInit(
            builder: (_, _) => const Scaffold(
              body: Daydudy(
                child: Column(
                  children: [DaydudyName(iconSize: 16), DaydudyDots()],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  testWidgets('日直の名前を出す', (tester) async {
    await pumpDaydudy(
      tester,
      const Dayduty(
        name: '',
        members: [Dayduty$Members$Item(id: 's1', name: 'テスト 太郎')],
      ),
    );

    expect(find.text('テスト 太郎'), findsOneWidget);
  });

  testWidgets('日直が2人以上の日は、1人ずつ3秒見せて順に替わる', (tester) async {
    await pumpDaydudy(
      tester,
      const Dayduty(
        name: '',
        members: [
          Dayduty$Members$Item(id: 's1', name: 'テスト 太郎'),
          Dayduty$Members$Item(id: 's2', name: 'テスト 花子'),
          Dayduty$Members$Item(id: 's3', name: 'テスト 次郎'),
        ],
      ),
    );

    expect(find.text('テスト 太郎'), findsOneWidget);
    expect(find.text('テスト 花子'), findsNothing);

    // 3秒見せ、0.7秒かけて替わる
    await tester.pump(const Duration(milliseconds: 2900));
    expect(find.text('テスト 太郎'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 900));
    expect(find.text('テスト 花子'), findsOneWidget);
    expect(find.text('テスト 太郎'), findsNothing);

    await tester.pump(const Duration(milliseconds: 3700));
    expect(find.text('テスト 次郎'), findsOneWidget);
  });

  testWidgets('最後の人の次は、最初の人に戻る', (tester) async {
    await pumpDaydudy(
      tester,
      const Dayduty(
        name: '',
        members: [
          Dayduty$Members$Item(id: 's1', name: 'テスト 太郎'),
          Dayduty$Members$Item(id: 's2', name: 'テスト 花子'),
        ],
      ),
    );

    await tester.pump(const Duration(milliseconds: 3700));
    expect(find.text('テスト 花子'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 3700));
    expect(find.text('テスト 太郎'), findsOneWidget);
    expect(find.text('テスト 花子'), findsNothing);
  });

  testWidgets('替わり目ちょうどの時刻でも、その時の人を出す', (tester) async {
    await pumpDaydudy(
      tester,
      Dayduty(
        name: '',
        members: [
          for (var i = 0; i < 12; i++)
            Dayduty$Members$Item(id: 's$i', name: 'テスト $i'),
        ],
      ),
    );

    // 11人目に替わり終わった時刻
    await tester.pump(const Duration(seconds: 37));

    expect(find.text('テスト 10'), findsOneWidget);
  });

  testWidgets('日直がいない日は、何も出さない', (tester) async {
    await pumpDaydudy(tester, const Dayduty(name: '', members: []));

    expect(find.byType(Text), findsNothing);
  });

  testWidgets('日直が替わった日も、新しい日直を1人ずつ替えて出す', (tester) async {
    Widget rotation(List<String> names) => MaterialApp(
      home: ScreenUtilInit(
        builder: (_, _) => Scaffold(
          body: DaydudyRotation(
            names: names,
            child: const DaydudyName(iconSize: 16),
          ),
        ),
      ),
    );
    await tester.pumpWidget(rotation(['テスト 太郎', 'テスト 花子']));
    await tester.pump(const Duration(seconds: 1));

    // 0時に次の日の日直を読み直したとき
    await tester.pumpWidget(rotation(['テスト 次郎', 'テスト 三郎']));
    expect(find.text('テスト 次郎'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 3700));
    expect(find.text('テスト 三郎'), findsOneWidget);
  });
}
