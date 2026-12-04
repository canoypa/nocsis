import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:nocsis/features/console/members/text_file_type.dart';
import 'package:web/web.dart' as web;

/// 手元のテキストファイルを選ばせて、中身を返す。選ばずに閉じたときと、読めなかったときは null を返す。
/// Excel が保存する CSV は Shift_JIS のことが多いので、UTF-8 で読めなければ Shift_JIS で読む。
/// UTF-16 の BOM があれば UTF-16 で読む
Future<TextFile?> pickTextFile({required String accept}) async {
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

  try {
    return await _read(file);
  } catch (_) {
    return null;
  }
}

/// 画面に落としたテキストファイルを受け取る。ファイルを画面の上に持ってきている間は
/// onDragging(true) を、離れると onDragging(false) を知らせる。
/// 落としたときは、読み終えてから onDropped と onDragging(false) を続けて知らせ、
/// 持ってきている間の見た目から読んだ後の見た目へ、間を挟まずに移れるようにする。
/// フォルダなど読めないものを落としたときは、onDragging(false) だけを知らせる。止める関数を返す
void Function() listenTextFileDrops({
  required void Function(bool dragging) onDragging,
  required void Function(TextFile file) onDropped,
}) {
  // 画面の中の要素をまたぐたびに enter と leave が対で届くので、数えて画面の外に出たかを見る
  var depth = 0;
  bool hasFiles(web.DragEvent event) =>
      event.dataTransfer?.types.toDart.any((type) => type.toDart == 'Files') ??
      false;

  final enter = ((web.DragEvent event) {
    if (!hasFiles(event)) return;
    if (depth++ == 0) onDragging(true);
  }).toJS;
  final over = ((web.DragEvent event) {
    // 止めないと、ブラウザがファイルを開いて画面を離れる
    if (hasFiles(event)) event.preventDefault();
  }).toJS;
  final leave = ((web.DragEvent event) {
    if (!hasFiles(event)) return;
    if (--depth == 0) onDragging(false);
  }).toJS;
  final drop = ((web.DragEvent event) {
    if (!hasFiles(event)) return;
    event.preventDefault();
    depth = 0;
    final file = event.dataTransfer?.files.item(0);
    if (file == null) {
      onDragging(false);
      return;
    }
    _read(file)
        .then(onDropped, onError: (_) {})
        .whenComplete(() => onDragging(false));
  }).toJS;

  final window = web.window;
  window.addEventListener('dragenter', enter);
  window.addEventListener('dragover', over);
  window.addEventListener('dragleave', leave);
  window.addEventListener('drop', drop);
  return () {
    window.removeEventListener('dragenter', enter);
    window.removeEventListener('dragover', over);
    window.removeEventListener('dragleave', leave);
    window.removeEventListener('drop', drop);
  };
}

/// テキストファイルを手元に保存させる。Excel が UTF-8 と分かるよう、先頭に BOM を付ける
void saveTextFile(TextFile file) {
  final blob = web.Blob(
    ['\uFEFF${file.text}'.toJS].toJS,
    web.BlobPropertyBag(type: 'text/csv;charset=utf-8'),
  );
  final url = web.URL.createObjectURL(blob);
  // 文書に付けていないリンクのクリックを無視するブラウザがあるので、付けてから押して外す
  final anchor = web.HTMLAnchorElement()
    ..href = url
    ..download = file.name;
  web.document.body?.append(anchor);
  anchor.click();
  anchor.remove();
  // 保存が始まる前に URL を消すと保存できないブラウザがあるので、少し待ってから消す
  Timer(const Duration(seconds: 1), () => web.URL.revokeObjectURL(url));
}

Future<TextFile> _read(web.File file) async => (
  name: file.name,
  text: _decode((await file.arrayBuffer().toDart).toDart.asUint8List()),
);

String _decode(Uint8List bytes) {
  final data = bytes.toJS;
  // Excel の「Unicode テキスト」は、BOM の付いた UTF-16
  if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
    return web.TextDecoder('utf-16le').decode(data);
  }
  if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
    return web.TextDecoder('utf-16be').decode(data);
  }
  try {
    return web.TextDecoder(
      'utf-8',
      web.TextDecoderOptions(fatal: true),
    ).decode(data);
  } catch (_) {
    return web.TextDecoder('shift_jis').decode(data);
  }
}
