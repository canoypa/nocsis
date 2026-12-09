import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
// ignore: implementation_imports
import 'package:mobile_scanner/src/web/web_library_versions.dart';

void main() {
  test('アプリと一緒に配る zxing-wasm は、mobile_scanner が使う版と同じ', () {
    final script = File('web/zxing-wasm/index.js').readAsStringSync();
    expect(script, contains('zxing-wasm@$zxingWasmVersion/'));
  });
}
