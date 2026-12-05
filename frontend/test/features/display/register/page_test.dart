import 'package:chopper/chopper.dart' as chopper;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocsis/generated/api_client/api.enums.swagger.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/features/display/register/page.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/displays.dart';
import 'package:nocsis/providers/me.dart';

import '../../../helpers/mock_api_client.dart';

void main() {
  late MockApi mockApi;
  late ProviderContainer container;

  setUpAll(() {
    registerFallbackValue(const DisplayCreateJson(code: '', name: ''));
  });

  Future<void> pumpPage(
    WidgetTester tester,
    int status, {
    String name = '黒板横',
    void Function()? beforeSubmit,
  }) async {
    mockApi = MockApi();
    when(
      () => mockApi.apiV1GroupsGroupIdDisplaysPost(
        groupId: any(named: 'groupId'),
        body: any(named: 'body'),
      ),
    ).thenAnswer(
      (_) async => chopper.Response(http.Response('', status), null),
    );
    when(() => mockApi.apiV1GroupsGroupIdDisplaysGet(groupId: 'g1')).thenAnswer(
      (_) async =>
          chopper.Response(http.Response('', 200), const Displays(items: [])),
    );

    final router = GoRouter(
      initialLocation: '/display/register',
      routes: [
        GoRoute(
          path: '/display/register',
          builder: (_, _) => const DisplayRegisterPage(code: '482913'),
        ),
        GoRoute(
          path: '/groups/:groupId/console/displays',
          builder: (_, state) => Text('一覧 ${state.pathParameters['groupId']}'),
        ),
      ],
    );

    container = ProviderContainer(
      overrides: [
        apiClientProvider.overrideWith((ref) async => mockApi),
        currentUidProvider.overrideWithValue('u1'),
        meProvider('u1').overrideWith(
          (ref) async => const Me(
            memberships: [
              Membership(
                group: MembershipGroup(id: 'viewer', name: '閲覧だけ'),
                permissions: [Permission.groupRead],
              ),
              Membership(
                group: MembershipGroup(id: 'g1', name: '1年1組'),
                permissions: [Permission.roleBindingCreate],
              ),
            ],
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '名前（任意）'), name);
    await tester.pump();
    beforeSubmit?.call();
    await tester.tap(find.widgetWithText(FilledButton, '登録'));
    await tester.pumpAndSettle();
  }

  testWidgets('登録できるグループに、読み取ったコードで登録して一覧へ移る', (tester) async {
    await pumpPage(tester, 201);

    verify(
      () => mockApi.apiV1GroupsGroupIdDisplaysPost(
        groupId: 'g1',
        body: const DisplayCreateJson(code: '482913', name: '黒板横'),
      ),
    ).called(1);
    expect(find.text('一覧 g1'), findsOneWidget);
  });

  testWidgets('コードが使えなければ、読み取り直すよう出す', (tester) async {
    await pumpPage(tester, 404);

    expect(
      find.text('コードが違うか、期限が切れています。ディスプレイの QR コードを読み取り直してください。'),
      findsOneWidget,
    );
  });

  testWidgets('名前は空のままでも登録できる', (tester) async {
    await pumpPage(tester, 201, name: '');

    verify(
      () => mockApi.apiV1GroupsGroupIdDisplaysPost(
        groupId: 'g1',
        body: const DisplayCreateJson(code: '482913', name: ''),
      ),
    ).called(1);
  });

  testWidgets('登録したら、そのグループの端末の一覧を読み直す', (tester) async {
    // コンソールの一覧から開いたときは、一覧の画面が消えきる前に登録し終えることがある
    await pumpPage(
      tester,
      201,
      beforeSubmit: () => container.listen(displaysProvider('g1'), (_, _) {}),
    );

    verify(() => mockApi.apiV1GroupsGroupIdDisplaysGet(groupId: 'g1'))
        .called(2);
  });
}
