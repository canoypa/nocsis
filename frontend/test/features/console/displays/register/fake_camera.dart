import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// テストの間だけ、カメラを [FakeCamera] に差し替える
FakeCamera useFakeCamera({MobileScannerException? startError}) {
  final original = MobileScannerPlatform.instance;
  addTearDown(() => MobileScannerPlatform.instance = original);
  return MobileScannerPlatform.instance = FakeCamera(startError: startError);
}

/// カメラの代わり。[read] で、映した QR コードを読み取らせる
class FakeCamera extends MobileScannerPlatform {
  /// 起動したときに返すエラー。カメラを拒まれたときなど
  final MobileScannerException? startError;

  FakeCamera({this.startError});

  final _barcodes = StreamController<BarcodeCapture?>.broadcast();
  var paused = false;

  /// 起動した回数。許可を求め直したかを見る
  var starts = 0;

  /// Web と同じく、pause の後は stop するまで読み取らない
  void read(String rawValue) {
    if (paused) return;
    _barcodes.add(BarcodeCapture(barcodes: [Barcode(rawValue: rawValue)]));
  }

  @override
  Stream<BarcodeCapture?> get barcodesStream => _barcodes.stream;

  @override
  Stream<TorchState> get torchStateStream => const Stream.empty();

  @override
  Stream<double> get zoomScaleStateStream => const Stream.empty();

  @override
  Widget buildCameraView() => const SizedBox.expand();

  @override
  Future<MobileScannerViewAttributes> start(StartOptions startOptions) async {
    starts++;
    if (startError case final error?) throw error;
    return const MobileScannerViewAttributes(
      cameraDirection: CameraFacing.back,
      currentTorchMode: TorchState.unavailable,
      size: Size(640, 640),
    );
  }

  @override
  Future<void> pause() async => paused = true;

  @override
  Future<void> stop() async => paused = false;

  @override
  Future<void> dispose() => stop();

  @override
  Future<void> updateScanWindow(Rect? window) async {}

  @override
  Future<void> resetZoomScale() async {}
}
