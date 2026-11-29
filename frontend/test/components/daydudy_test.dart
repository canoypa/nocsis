import 'package:chopper/chopper.dart' as chopper;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocsis/components/daydudy.dart';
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
            builder: (_, _) => const Scaffold(body: Daydudy()),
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

  testWidgets('日直が2人の日は、1人ずつ行を分けて出す', (tester) async {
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

    expect(find.text('テスト 太郎'), findsOneWidget);
    expect(find.text('テスト 花子'), findsOneWidget);
  });

  testWidgets('日直がいない日は、何も出さない', (tester) async {
    await pumpDaydudy(tester, const Dayduty(name: '', members: []));

    expect(find.byType(Text), findsNothing);
  });
}
