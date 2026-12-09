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
/// 開いただけでブラウザにカメラの許可を求めない。
/// 許可されなかったら、またボタンを出す。許可を求めるダイアログを閉じただけなら、押し直すと求め直せる
class CodeScanner extends StatefulWidget {
  /// null のうちは、カメラがあるか調べている
  final CameraAvailability? availability;
  final ValueChanged<String> onCode;

  /// カメラが許可されなかった。拒まれたのか、ダイアログを閉じただけなのかは、許可を問い合わせ直して分かる
  final VoidCallback onRefused;

  const CodeScanner({
    super.key,
    required this.availability,
    required this.onCode,
    required this.onRefused,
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
  bool _read = false;

  /// 起動しようとして、カメラを許可されなかった
  bool _refused = false;

  @override
  void initState() {
    super.initState();
    _onAvailability(widget.availability);
  }

  @override
  void didUpdateWidget(CodeScanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.availability != oldWidget.availability) {
      _onAvailability(widget.availability);
    }
  }

  void _onAvailability(CameraAvailability? availability) {
    if (availability != .granted) return;
    // build の最中なので、起動は次のフレームで始める
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _start();
    });
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    if (_starting || _controller != null) return;
    setState(() {
      _starting = true;
      _refused = false;
    });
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
      )..addListener(_onCameraState);
    });
  }

  void _onCameraState() {
    final error = _controller?.value.error;
    if (error?.errorCode != MobileScannerErrorCode.permissionDenied) return;
    _refused = true;
    _dropController();
    widget.onRefused();
  }

  Future<void> _dropController() async {
    final controller = _controller?..removeListener(_onCameraState);
    setState(() => _controller = null);
    // 映像の部品が外れてから捨てる
    await WidgetsBinding.instance.endOfFrame;
    await controller?.dispose();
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
    // controller の stop と start で読み取りに戻さないのは、Web の mobile_scanner が
    // pause の後の stop を何もせず、start で読み取りを再開しないため
    _read = false;
    await _dropController();
    if (mounted) await _start();
  }

  /// 映像の下の端に出す、読み取りの状態
  Widget _status(Widget chip) => Align(
    alignment: Alignment.bottomCenter,
    child: Padding(padding: const EdgeInsets.all(16), child: chip),
  );

  Widget _message(BuildContext context, String text) => Text(
    text,
    textAlign: TextAlign.center,
    style: Theme.of(context).textTheme.bodyLarge
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
  );

  Widget _failure(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: _message(context, 'カメラを使えませんでした。'),
    ),
  );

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
              // 止めた映像を、アプリに戻ったときに動かし直さない
              useAppLifecycleState: !_read,
              errorBuilder: (context, _) => _failure(context),
              overlayBuilder: (context, _) => _read
                  ? ColoredBox(
                      color: Colors.black54,
                      child: Stack(
                        children: [
                          Center(
                            child: FilledButton.tonalIcon(
                              onPressed: _readAgain,
                              icon: const Icon(Symbols.qr_code_scanner),
                              label: const Text('もう一度読み取る'),
                            ),
                          ),
                          _status(
                            Chip(
                              avatar: Icon(
                                Symbols.check_circle,
                                color: colorScheme.primary,
                              ),
                              label: const Text('読み取りました'),
                            ),
                          ),
                        ],
                      ),
                    )
                  : _status(const Chip(label: Text('QR コードにカメラを向けてください'))),
            ),
            // 許可があれば、起動を待つ間もボタンを出さない。許可があっても OS が
            // ブラウザにカメラを使わせていなければ起動できないので、そのときはボタンを出す
            null
                when widget.availability == null ||
                    (widget.availability == .granted && !_refused) ||
                    _starting =>
              const SizedBox.expand(),
            // ページからは許可を求め直せないので、押せるものを出さない
            null when widget.availability == .denied => Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: _message(context, 'カメラが許可されていません。サイトの設定で許可してください。'),
              ),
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
