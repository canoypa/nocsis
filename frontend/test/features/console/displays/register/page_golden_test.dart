// 字形の描き方が OS で違い、macOS で撮った画像は CI の ubuntu と合わない
@TestOn('linux')
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:nocsis/features/console/displays/register/camera_availability.dart';
import 'package:nocsis/features/console/displays/register/camera_availability_provider.dart';
import 'package:nocsis/features/console/displays/register/page.dart';
import 'package:nocsis/features/console/displays/register/touch_device_provider.dart';
import 'package:nocsis/generated/api_client/api.enums.swagger.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/providers/current_group_id.dart';
import 'package:nocsis/providers/me.dart';
import 'package:nocsis/themes/app.dart';

import '../../../../helpers/app_fonts.dart';
import 'fake_camera.dart';

void main() {
  setUpAll(loadAppFonts);

  Membership membership(String id, String name) => Membership(
    group: MembershipGroup(id: id, name: name),
    permissions: Permission.values.toList(),
  );

  Future<void> pumpPage(
    WidgetTester tester, {
    required Size size,
    CameraAvailability camera = CameraAvailability.none,
    String? code,
    List<Membership>? memberships,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentGroupIdProvider.overrideWithValue('g1'),
          touchDeviceProvider.overrideWithValue(
            camera != CameraAvailability.none,
          ),
          cameraAvailabilityProvider.overrideWith((ref) async => camera),
          currentUidProvider.overrideWithValue('u1'),
          meProvider('u1').overrideWith(
            (ref) async =>
                Me(memberships: memberships ?? [membership('g1', '3年1組')]),
          ),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: lightTheme,
          home: RegisterDisplayPage(code: code),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('スマートフォンで、カメラの許可がまだのとき', (tester) async {
    await pumpPage(
      tester,
      size: const Size(412, 915),
      camera: CameraAvailability.prompt,
    );

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/compact.png'),
    );
  });

  testWidgets('スマートフォンで、QR コードから開いたとき', (tester) async {
    await pumpPage(
      tester,
      size: const Size(412, 915),
      camera: CameraAvailability.granted,
      code: '482915',
    );

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/compact_from_qr_one_group.png'),
    );
  });

  testWidgets('スマートフォンの幅で、QR コードから開いたとき (グループが2つ)', (tester) async {
    await pumpPage(
      tester,
      size: const Size(412, 915),
      code: '482915',
      memberships: [membership('g1', '3年1組'), membership('g2', '3年2組')],
    );

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/compact_from_qr.png'),
    );
  });

  testWidgets('スマートフォンで、カメラが拒まれているとき', (tester) async {
    await pumpPage(
      tester,
      size: const Size(412, 915),
      camera: CameraAvailability.denied,
    );

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/compact_denied.png'),
    );
  });

  testWidgets('PC の広い幅', (tester) async {
    await pumpPage(tester, size: const Size(1280, 800));

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/wide.png'),
    );
  });

  testWidgets('スマートフォンで、QR コードを読み取っているとき', (tester) async {
    MobileScannerPlatform.instance = FakeCamera();
    await pumpPage(
      tester,
      size: const Size(412, 915),
      camera: CameraAvailability.granted,
    );

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/compact_scanning.png'),
    );
  });

  testWidgets('スマートフォンで、QR コードを読み取ったとき', (tester) async {
    final camera = FakeCamera();
    MobileScannerPlatform.instance = camera;
    await pumpPage(
      tester,
      size: const Size(412, 915),
      camera: CameraAvailability.granted,
    );
    camera.read('https://nocsis.app/display/register?code=482915');
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/compact_read.png'),
    );
  });
}
