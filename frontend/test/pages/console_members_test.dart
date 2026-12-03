import 'dart:async';

import 'package:chopper/chopper.dart' as chopper;
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocsis/generated/api_client/api.enums.swagger.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/auth.dart';
import 'package:nocsis/providers/firebase.dart';
import 'package:nocsis/routes/router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/mock_api_client.dart';

chopper.Response<T> _response<T>(int status, [T? body]) =>
    chopper.Response(http.Response('', status), body);

const _path = '/groups/g1/console/member';

void main() {
  late MockApi mockApi;
  late ProviderContainer container;
  late List<Member> members;

  void givenMembers(List<String> names) {
    members = [
      for (final (index, name) in names.indexed)
        Member(id: 'm${index + 1}', number: index + 1, name: name),
    ];
  }

  setUpAll(() {
    registerFallbackValue(const MembersCreateJson(names: []));
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    mockApi = MockApi();
    givenMembers(['生徒 一郎', '生徒 二郎', '生徒 三郎']);
    when(() => mockApi.apiV1MeGet()).thenAnswer(
      (_) async => _response(
        200,
        Me(
          memberships: [
            Membership(
              group: const MembershipGroup(id: 'g1', name: '3年1組'),
              permissions: Permission.values.toList(),
            ),
          ],
        ),
      ),
    );
    when(() => mockApi.apiV1GroupsGroupIdMembersGet(groupId: 'g1'))
        .thenAnswer((_) async => _response(200, Members(items: members)));
    container = ProviderContainer(
      overrides: [
        firebaseAuthProvider.overrideWithValue(
          MockFirebaseAuth(signedIn: true),
        ),
        // モックユーザーのアバターは外部の画像で、テストでは読み込めずに失敗する
        authProvider.overrideWith((ref) => const Stream.empty()),
        apiClientProvider.overrideWith((ref) async => mockApi),
      ],
      retry: (_, _) => null,
    );
  });

  tearDown(() => container.dispose());

  Future<void> pumpApp(WidgetTester tester, String location) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.binding.platformDispatcher.defaultRouteNameTestValue = location;
    addTearDown(
      tester.binding.platformDispatcher.clearDefaultRouteNameTestValue,
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: Consumer(
          builder: (context, ref, child) =>
              MaterialApp.router(routerConfig: ref.watch(routerProvider)),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  String currentLocation() => container
      .read(routerProvider)
      .routeInformationProvider
      .value
      .uri
      .toString();

  testWidgets('メンバーの画面の URL に留まり、出席番号の順に並べる', (tester) async {
    await pumpApp(tester, _path);

    expect(currentLocation(), _path);
    // 上から順に、同じ高さに番号と名前が並ぶ
    double top(String text) => tester.getCenter(find.text(text)).dy;
    final rows = [
      (top('1'), top('生徒 一郎')),
      (top('2'), top('生徒 二郎')),
      (top('3'), top('生徒 三郎')),
    ];
    expect(rows.map((r) => r.$1), rows.map((r) => r.$2));
    expect(rows.map((r) => r.$1).toList(), [...rows.map((r) => r.$1)]..sort());
  });

  testWidgets('いなければ、まだいないと出す', (tester) async {
    givenMembers([]);

    await pumpApp(tester, _path);

    expect(find.text('まだいません。'), findsOneWidget);
  });

  testWidgets('追加のダイアログの URL に留まり、名前を送って閉じる', (tester) async {
    when(
      () => mockApi.apiV1GroupsGroupIdMembersPost(
        groupId: 'g1',
        body: any(named: 'body'),
      ),
    ).thenAnswer(
      (_) async => _response(
        201,
        const Members(
          items: [Member(id: 'm4', number: 4, name: '生徒 四郎')],
        ),
      ),
    );
    await pumpApp(tester, '$_path/add');
    expect(currentLocation(), '$_path/add');

    await tester.enterText(find.byType(TextField), ' 生徒 四郎 ');
    await tester.pump();
    await tester.tap(find.widgetWithText(TextButton, '追加'));
    await tester.pumpAndSettle();

    final body =
        verify(
              () => mockApi.apiV1GroupsGroupIdMembersPost(
                groupId: 'g1',
                body: captureAny(named: 'body'),
              ),
            ).captured.single
            as MembersCreateJson;
    expect(body.names, ['生徒 四郎']);
    expect(find.text('メンバーを追加'), findsNothing);
  });

  /// クリップボードにこの文字を入れておく
}
