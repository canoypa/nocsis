import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:nocsis/features/console/displays/register/camera_availability.dart';
import 'package:nocsis/features/console/displays/register/code_scanner.dart';

import 'fake_camera.dart';

void main() {
  test('登録の URL からコードを取り出す。ドメインは問わない', () {
    expect(
      CodeScanner.codeOf('https://nocsis.app/display/register?code=482915'),
      '482915',
    );
    expect(
      CodeScanner.codeOf(
        'https://nocsis-development.web.app/display/register?code=482915',
      ),
      '482915',
    );
  });

  for (final (name, raw) in [
    ('壊れた %エンコード', 'https://nocsis.app/display/register?code=%FF'),
    ('登録でない URL', 'https://nocsis.app/display?code=482915'),
    ('6桁でないコード', 'https://nocsis.app/display/register?code=48291'),
    ('URL でない文字', '482915'),
  ]) {
    test('$nameからは取り出さない', () {
      expect(CodeScanner.codeOf(raw), isNull);
    });
  }

  group('カメラで読み取る', () {
    late FakeCamera camera;
    late List<String> codes;
    const url = 'https://nocsis.app/display/register?code=482915';

    setUp(() {
      camera = useFakeCamera();
      codes = [];
    });

    Future<void> pumpScanner(WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CodeScanner(
              availability: CameraAvailability.granted,
              onCode: codes.add,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('読み取ったら映像を止め、映し続けても続けて渡さない', (tester) async {
      await pumpScanner(tester);
      expect(find.text('QR コードにカメラを向けてください'), findsOneWidget);

      camera.read(url);
      await tester.pumpAndSettle();
      camera.read(url);
      await tester.pumpAndSettle();

      expect(codes, ['482915']);
      expect(camera.paused, isTrue);
      expect(find.text('読み取りました。タップすると読み直します'), findsOneWidget);
    });

    testWidgets('止めた映像を押すと、また読み取る', (tester) async {
      await pumpScanner(tester);
      camera.read(url);
      await tester.pumpAndSettle();

      await tester.tap(find.text('読み取りました。タップすると読み直します'));
      await tester.pumpAndSettle();
      camera.read(url);
      await tester.pumpAndSettle();

      expect(codes, ['482915', '482915']);
    });

    testWidgets('登録の QR コードでなければ、止めずに読み続ける', (tester) async {
      await pumpScanner(tester);
      camera.read('https://example.com/');
      await tester.pumpAndSettle();

      expect(codes, isEmpty);
      expect(camera.paused, isFalse);
      expect(find.text('QR コードにカメラを向けてください'), findsOneWidget);
    });

    testWidgets('カメラを拒まれたら、読み取りの状態を出さず、許可の仕方だけを出す', (tester) async {
      useFakeCamera(
        startError: const MobileScannerException(
          errorCode: MobileScannerErrorCode.permissionDenied,
        ),
      );
      await pumpScanner(tester);

      expect(find.textContaining('カメラが許可されていません'), findsOneWidget);
      expect(find.text('QR コードにカメラを向けてください'), findsNothing);
    });
  });
}
