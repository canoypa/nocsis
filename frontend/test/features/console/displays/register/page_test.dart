import 'dart:async';

import 'package:chopper/chopper.dart' as chopper;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocsis/features/console/displays/register/camera_availability.dart';
import 'package:nocsis/features/console/displays/register/camera_availability_provider.dart';
import 'package:nocsis/features/console/displays/register/code_field.dart';
import 'package:nocsis/features/console/displays/register/code_scanner.dart';
import 'package:nocsis/features/console/displays/register/page.dart';
import 'package:nocsis/features/console/displays/register/touch_device_provider.dart';
import 'package:nocsis/generated/api_client/api.enums.swagger.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/current_group_id.dart';
import 'package:nocsis/providers/me.dart';

import '../../../../helpers/mock_api_client.dart';

void main() {
  Membership membership(String id, String name) => Membership(
    group: MembershipGroup(id: id, name: name),
    permissions: Permission.values.toList(),
  );

  Future<void> pumpPage(
    WidgetTester tester, {
    CameraAvailability camera = CameraAvailability.none,
    String? code,
    List<Membership>? memberships,
    MockApi? api,
  }) async {
    tester.view.physicalSize = const Size(412, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentGroupIdProvider.overrideWithValue('g1'),
          if (api != null) apiClientProvider.overrideWith((ref) async => api),
          touchDeviceProvider.overrideWithValue(
            camera != CameraAvailability.none,
          ),
          cameraAvailabilityProvider.overrideWith(
            (ref) => Stream.value(camera),
          ),
          currentUidProvider.overrideWithValue('u1'),
          meProvider('u1').overrideWith(
            (ref) async =>
                Me(memberships: memberships ?? [membership('g1', '3年1組')]),
          ),
        ],
        child: MaterialApp(home: RegisterDisplayPage(code: code)),
      ),
    );
    await tester.pumpAndSettle();
  }

  bool codeFocused(WidgetTester tester) => tester
      .widget<EditableText>(
        find.descendant(
          of: find.byType(CodeField),
          matching: find.byType(EditableText),
        ),
      )
      .focusNode
      .hasFocus;

  testWidgets('読み取りの欄が無ければ、開いてすぐコードの欄に合わせる', (tester) async {
    await pumpPage(tester);

    expect(codeFocused(tester), isTrue);
  });

  testWidgets('読み取りの欄があれば、映像を隠さないよう、コードの欄に合わせない', (tester) async {
    await pumpPage(tester, camera: CameraAvailability.prompt);

    expect(codeFocused(tester), isFalse);
  });

  testWidgets('コードが入っていれば、打つものが無いので、コードの欄に合わせない', (tester) async {
    await pumpPage(tester, code: '482915');

    expect(codeFocused(tester), isFalse);
  });

  testWidgets('カメラの許可がまだなら、QR コードの読み取りに、カメラを起動するボタンを出す', (tester) async {
    await pumpPage(tester, camera: CameraAvailability.prompt);

    expect(find.byType(CodeScanner), findsOneWidget);
    expect(find.text('QR コードを読み取る'), findsOneWidget);
  });

  testWidgets('カメラが拒まれていれば、QR コードの読み取りに、カメラの許可の仕方だけを出す', (tester) async {
    await pumpPage(tester, camera: CameraAvailability.denied);

    expect(find.text('カメラが許可されていません。サイトの設定で許可してください。'), findsOneWidget);
    expect(find.text('QR コードを読み取る'), findsNothing);
  });

  testWidgets('QR コードの読み取りを一番上に、コードの欄をその下に出す', (tester) async {
    await pumpPage(tester, camera: CameraAvailability.prompt);

    expect(
      tester.getTopLeft(find.byType(CodeScanner)).dy,
      lessThan(tester.getTopLeft(find.widgetWithText(TextField, 'コード')).dy),
    );
  });

  testWidgets('タッチの端末でないかカメラが無ければ、QR コードの読み取りを出さない', (tester) async {
    await pumpPage(tester);

    expect(find.byType(CodeScanner), findsNothing);
    expect(find.text('ディスプレイに表示されているコードを入力してください。'), findsOneWidget);
  });

  testWidgets('QR コードから開いたときは、コードを入れておき、QR コードの読み取りを出さない', (tester) async {
    await pumpPage(tester, camera: CameraAvailability.granted, code: '482915');

    expect(find.byType(CodeScanner), findsNothing);
    expect(
      tester
          .widget<TextField>(find.widgetWithText(TextField, 'コード'))
          .controller!
          .text,
      '482915',
    );
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '登録'))
          .onPressed,
      isNotNull,
    );
  });

  testWidgets('登録できるグループが1つなら、グループを選ばせない', (tester) async {
    await pumpPage(tester, code: '482915');

    expect(find.widgetWithText(DropdownMenu<String>, 'グループ'), findsNothing);
  });

  testWidgets('登録できるグループが2つ以上なら、グループを選ばせる', (tester) async {
    await pumpPage(
      tester,
      code: '482915',
      memberships: [
        membership('g1', '3年1組'),
        membership('g2', '3年2組'),
        Membership(
          group: const MembershipGroup(id: 'g3', name: '見るだけ'),
          permissions: const [Permission.groupRead],
        ),
      ],
    );

    await tester.tap(find.byType(DropdownMenu<String>));
    await tester.pumpAndSettle();

    expect(find.text('3年2組'), findsWidgets);
    expect(find.text('見るだけ'), findsNothing);
  });

  testWidgets('登録の返事を待つ間は、グループを切り替えられない', (tester) async {
    registerFallbackValue(const DisplayCreateJson(code: '', name: ''));
    final api = MockApi();
    final response = Completer<chopper.Response<Display>>();
    when(
      () => api.apiV1GroupsGroupIdDisplaysPost(
        groupId: 'g1',
        body: any(named: 'body'),
      ),
    ).thenAnswer((_) => response.future);

    await pumpPage(
      tester,
      code: '482915',
      memberships: [membership('g1', '3年1組'), membership('g2', '3年2組')],
      api: api,
    );
    await tester.tap(find.widgetWithText(FilledButton, '登録'));
    await tester.pump();

    expect(
      tester
          .widget<DropdownMenu<String>>(find.byType(DropdownMenu<String>))
          .enabled,
      isFalse,
    );

    response.complete(chopper.Response(http.Response('', 404), null));
    await tester.pumpAndSettle();
  });
}
