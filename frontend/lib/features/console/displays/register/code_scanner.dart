import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:nocsis/features/console/displays/register/barcode_library.dart';
import 'package:nocsis/routes/router.dart';

/// 教室ディスプレイの QR コードをカメラで読み取り、登録のコードを渡す。
/// 同じ QR を映している間は、続けて同じコードを渡す
///
/// カメラはボタンを押してから起動する。開いただけでブラウザにカメラの許可を求めない
class CodeScanner extends StatefulWidget {
  final ValueChanged<String> onCode;

  const CodeScanner({super.key, required this.onCode});

  /// QR コードが指す登録の URL から、コードを取り出す。登録の URL でなければ null。
  /// ドメインは見ない。Staging はドメインが2つあり、端末とスマホで違うドメインを開いていることがある
  static String? codeOf(String? rawValue) {
    final uri = rawValue == null ? null : Uri.tryParse(rawValue);
    if (uri == null || uri.path != DisplayRegisterPageRoute.path) return null;
    final String? code;
    try {
      code = uri.queryParameters['code'];
    } on FormatException {
      return null;
    }
    return code != null && RegExp(r'^\d{6}$').hasMatch(code) ? code : null;
  }

  @override
  State<CodeScanner> createState() => _CodeScannerState();
}

class _CodeScannerState extends State<CodeScanner> {
  MobileScannerController? _controller;
  bool _failed = false;

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    try {
      await loadBarcodeLibrary();
    } catch (_) {
      if (mounted) setState(() => _failed = true);
      return;
    }
    if (!mounted) return;
    setState(
      () => _controller = MobileScannerController(
        formats: const [BarcodeFormat.qrCode],
      ),
    );
  }

  void _onDetect(BarcodeCapture capture) {
    for (final barcode in capture.barcodes) {
      final code = CodeScanner.codeOf(barcode.rawValue);
      if (code == null) continue;
      widget.onCode(code);
      return;
    }
  }

  Widget _failure(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          'カメラを使えませんでした。',
          style: Theme.of(context).textTheme.bodyLarge
              ?.copyWith(color: colorScheme.onSurfaceVariant),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return AspectRatio(
      aspectRatio: 1,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: ColoredBox(
          color: colorScheme.surfaceContainerHighest,
          child: switch (_controller) {
            _ when _failed => _failure(context),
            final controller? => MobileScanner(
              controller: controller,
              onDetect: _onDetect,
              errorBuilder: (context, _) => _failure(context),
            ),
            null => Center(
              child: FilledButton.tonalIcon(
                onPressed: _start,
                icon: const Icon(Symbols.qr_code_scanner),
                label: const Text('QR コードを読み取る'),
              ),
            ),
          },
        ),
      ),
    );
  }
}
