import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:nocsis/features/console/displays/register/barcode_library.dart';
import 'package:nocsis/features/console/displays/register/camera_availability.dart';
import 'package:nocsis/routes/router.dart';

/// 教室ディスプレイの QR コードをカメラで読み取り、登録のコードを渡す。
/// 読み取ったら、その時点の映像を残して止める。映し続けていても、手で直したコードを上書きしない
///
/// カメラの許可があれば、開いてすぐ起動する。まだなら、ボタンを押してから起動する。
/// 開いただけでブラウザにカメラの許可を求めない
class CodeScanner extends StatefulWidget {
  /// null のうちは、カメラがあるか調べている
  final CameraAvailability? availability;
  final ValueChanged<String> onCode;

  const CodeScanner({
    super.key,
    required this.availability,
    required this.onCode,
  });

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
  bool _starting = false;
  bool _failed = false;
  bool _denied = false;
  bool _read = false;

  @override
  void initState() {
    super.initState();
    _onAvailability(widget.availability);
  }

  @override
  void didUpdateWidget(CodeScanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.availability == null) _onAvailability(widget.availability);
  }

  void _onAvailability(CameraAvailability? availability) {
    switch (availability) {
      case .granted:
        // build の最中なので、起動は次のフレームで始める
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _start();
        });
      case .denied:
        _denied = true;
      case .prompt || .none || null:
        break;
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    if (_starting || _controller != null) return;
    setState(() => _starting = true);
    try {
      await loadBarcodeLibrary();
    } catch (_) {
      if (mounted) {
        setState(() {
          _starting = false;
          _failed = true;
        });
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      _starting = false;
      _controller = MobileScannerController(
        formats: const [BarcodeFormat.qrCode],
      );
    });
  }

  void _onDetect(BarcodeCapture capture) {
    if (_read) return;
    for (final barcode in capture.barcodes) {
      final code = CodeScanner.codeOf(barcode.rawValue);
      if (code == null) continue;
      _controller?.pause();
      HapticFeedback.vibrate();
      setState(() => _read = true);
      widget.onCode(code);
      return;
    }
  }

  Future<void> _readAgain() async {
    // controller の stop と start で読み直さないのは、Web の mobile_scanner が
    // pause の後の stop を何もせず、start で読み取りを再開しないため
    final controller = _controller;
    setState(() {
      _read = false;
      _controller = null;
    });
    // 映像の部品が外れてから捨てる
    await WidgetsBinding.instance.endOfFrame;
    await controller?.dispose();
    if (mounted) await _start();
  }

  /// 映像の下の端に出す、読み取りの状態
  Widget _status(Widget chip) => Align(
    alignment: Alignment.bottomCenter,
    child: Padding(padding: const EdgeInsets.all(16), child: chip),
  );

  Widget _failure(BuildContext context, {required bool denied}) {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          denied
              ? 'カメラが許可されていません。QR コードを読み取るには、ブラウザの設定でカメラを許可してください。'
              : 'カメラを使えませんでした。',
          textAlign: TextAlign.center,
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
            _ when _failed || _denied => _failure(context, denied: _denied),
            final controller? => MobileScanner(
              controller: controller,
              onDetect: _onDetect,
              // 止めた映像を、アプリに戻ったときに動かし直さない
              useAppLifecycleState: !_read,
              errorBuilder: (context, error) => _failure(
                context,
                denied:
                    error.errorCode == MobileScannerErrorCode.permissionDenied,
              ),
              overlayBuilder: (context, _) => _read
                  ? Material(
                      color: Colors.black54,
                      child: InkWell(
                        onTap: _readAgain,
                        child: _status(
                          Chip(
                            avatar: Icon(
                              Symbols.check_circle,
                              color: colorScheme.primary,
                            ),
                            label: const Text('読み取りました。タップすると読み直します'),
                          ),
                        ),
                      ),
                    )
                  : _status(const Chip(label: Text('QR コードにカメラを向けてください'))),
            ),
            // 許可があれば、起動を待つ間もボタンを出さない
            null when widget.availability != .prompt || _starting =>
              const SizedBox.expand(),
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
