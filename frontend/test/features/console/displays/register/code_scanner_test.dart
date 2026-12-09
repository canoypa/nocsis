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
    late int refusals;
    const url = 'https://nocsis.app/display/register?code=482915';

    setUp(() {
      camera = useFakeCamera();
      codes = [];
      refusals = 0;
    });

    Future<void> pumpScanner(
      WidgetTester tester, {
      CameraAvailability availability = CameraAvailability.granted,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CodeScanner(
              availability: availability,
              onCode: codes.add,
              onRefused: () => refusals++,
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
      expect(find.text('読み取りました'), findsOneWidget);
    });

    testWidgets('「もう一度読み取る」を押すと、また読み取る', (tester) async {
      await pumpScanner(tester);
      camera.read(url);
      await tester.pumpAndSettle();

      await tester.tap(find.text('もう一度読み取る'));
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

    const refused = MobileScannerException(
      errorCode: MobileScannerErrorCode.permissionDenied,
    );

    testWidgets('許可されなかったら、許可を問い合わせ直させ、ボタンに戻す', (tester) async {
      useFakeCamera(startError: refused);
      await pumpScanner(tester, availability: CameraAvailability.prompt);

      await tester.tap(find.text('QR コードを読み取る'));
      await tester.pumpAndSettle();

      expect(refusals, 1);
      expect(find.text('QR コードを読み取る'), findsOneWidget);
      expect(find.text('QR コードにカメラを向けてください'), findsNothing);
    });

    testWidgets('許可を求めるダイアログを閉じただけなら、押し直すと許可を求め直す', (tester) async {
      final camera = useFakeCamera(startError: refused);
      await pumpScanner(tester, availability: CameraAvailability.prompt);

      await tester.tap(find.text('QR コードを読み取る'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('QR コードを読み取る'));
      await tester.pumpAndSettle();

      expect(camera.starts, 2);
    });

    testWidgets('許可されているのに起動を断られたら、ボタンを出す', (tester) async {
      useFakeCamera(startError: refused);
      await pumpScanner(tester);

      expect(refusals, 1);
      expect(find.text('QR コードを読み取る'), findsOneWidget);
    });

    testWidgets('拒まれていれば、求め直せないので、許可の仕方だけを出す', (tester) async {
      final camera = useFakeCamera(startError: refused);
      await pumpScanner(tester, availability: CameraAvailability.denied);

      expect(find.text('カメラが許可されていません。サイトの設定で許可してください。'), findsOneWidget);
      expect(find.text('QR コードを読み取る'), findsNothing);
      expect(camera.starts, 0);
    });

    testWidgets('拒まれた後にサイトの設定で許可されたら、そのままカメラを起動する', (tester) async {
      final camera = useFakeCamera();
      await pumpScanner(tester, availability: CameraAvailability.denied);
      await pumpScanner(tester);

      expect(camera.starts, 1);
      expect(find.text('QR コードにカメラを向けてください'), findsOneWidget);
    });
  });
}
