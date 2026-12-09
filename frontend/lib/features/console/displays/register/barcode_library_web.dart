import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// mobile_scanner は、この id の script があれば読み込み直さない
const _scriptId = 'mobile-scanner-zxing-wasm';

/// アプリと一緒に配る zxing-wasm。版は mobile_scanner が使う版にそろえる
const _zxingWasmPath = 'zxing-wasm';

@JS('ZXingWASM.setZXingModuleOverrides')
external void _setZXingModuleOverrides(_ZXingModuleOverrides overrides);

extension type _ZXingModuleOverrides._(JSObject _) implements JSObject {
  external factory _ZXingModuleOverrides({JSFunction locateFile});
}

@JS('BarcodeDetector.getSupportedFormats')
external JSPromise<JSArray<JSString>> _barcodeDetectorFormats();

/// mobile_scanner と同じ見分け方。BarcodeDetector があっても、読める形式が無ければ zxing-wasm を使う
Future<bool> _hasBarcodeDetector() async {
  try {
    return (await _barcodeDetectorFormats().toDart).toDart.isNotEmpty;
  } catch (_) {
    return false;
  }
}

Future<void>? _loading;

/// QR コードを読むのは mobile_scanner で、ブラウザの BarcodeDetector があればそれを使い、
/// 無ければ zxing-wasm を使う。zxing-wasm を、mobile_scanner の既定の jsDelivr でなく
/// アプリと同じ場所から読み込んでおく。BarcodeDetector があれば何も読み込まない
Future<void> loadBarcodeLibrary() =>
    _loading ??= _load().catchError((Object error) {
      _loading = null;
      throw error;
    });

Future<void> _load() async {
  if (await _hasBarcodeDetector()) return;

  final base = web.document.baseURI;
  final script = web.HTMLScriptElement()
    ..id = _scriptId
    ..src = Uri.parse(base).resolve('$_zxingWasmPath/index.js').toString();
  final loaded = Completer<void>();
  script
    ..onload = (web.Event _) {
      loaded.complete();
    }.toJS
    ..onerror = (web.Event _) {
      script.remove();
      loaded.completeError(StateError('zxing-wasm を読み込めませんでした'));
    }.toJS;
  web.document.head!.append(script);
  await loaded.future;

  try {
    _setZXingModuleOverrides(
      _ZXingModuleOverrides(
        locateFile: (String path, String _) {
          return Uri.parse(base).resolve('$_zxingWasmPath/$path').toString();
        }.toJS,
      ),
    );
  } catch (_) {
    // script を残すと、mobile_scanner は読み込めたものとして扱う
    script.remove();
    rethrow;
  }
}
