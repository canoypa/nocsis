import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// 手元のテキストファイルを選ばせて、中身を返す。選ばずに閉じたら null を返す。
/// Excel が保存する CSV は Shift_JIS のことが多いので、UTF-8 で読めなければ Shift_JIS で読む
Future<String?> pickTextFile({required String accept}) async {
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = accept;
  final picked = Completer<web.File?>();

  input.onchange = ((web.Event _) {
    picked.complete(input.files?.item(0));
  }).toJS;
  input.oncancel = ((web.Event _) {
    if (!picked.isCompleted) picked.complete(null);
  }).toJS;
  input.click();

  final file = await picked.future;
  if (file == null) return null;

  final bytes = (await file.arrayBuffer().toDart).toDart.asUint8List();
  return _decode(bytes);
}

String _decode(Uint8List bytes) {
  final data = bytes.toJS;
  try {
    return web.TextDecoder(
      'utf-8',
      web.TextDecoderOptions(fatal: true),
    ).decode(data);
  } catch (_) {
    return web.TextDecoder('shift_jis').decode(data);
  }
}
