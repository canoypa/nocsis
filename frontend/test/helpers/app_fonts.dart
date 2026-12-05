import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';

/// アプリが google_fonts で取りに行くのと同じ Noto Sans JP のファイルの sha256 を、
/// google_fonts が TextStyle に付けるファミリー名ごとに持つ
///
/// google_fonts の版を上げてファイルが変わったら、google_fonts の notoSansJp の表に合わせる。
/// ここに無い weight の字は四角で描かれ、画像の差分で分かる
const _notoSansJpFiles = {
  'NotoSansJP_regular':
      '0eba77a9f62df60eda7b56719cf57bbfbd8434583f2a137a9b91d4d67cf420c0',
  'NotoSansJP_500':
      '1c4b8fd576578c2b1f556002f9cbb7ffe2438f764d680d47991d9a6c1458b239',
};

/// ゴールデンテストで、アプリと同じフォントで描けるようにする
///
/// 読み込まないと、テストの既定の FlutterTest フォントで四角が並ぶ
Future<void> loadAppFonts() async {
  await _loadFontManifest();
  await _loadNotoSansJp();
}

/// pubspec と依存パッケージが持つフォント (Material Symbols など)
Future<void> _loadFontManifest() async {
  final manifest = jsonDecode(
    await rootBundle.loadString('FontManifest.json'),
  ) as List<dynamic>;
  for (final family in manifest.cast<Map<String, dynamic>>()) {
    final loader = FontLoader(family['family'] as String);
    for (final font in (family['fonts'] as List).cast<Map<String, dynamic>>()) {
      loader.addFont(rootBundle.load(font['asset'] as String));
    }
    await loader.load();
  }
}

/// 5MB 余りのファイルを weight ごとにリポジトリへ置かず、google_fonts と同じ URL から取って
/// .dart_tool に置く
Future<void> _loadNotoSansJp() async {
  for (final MapEntry(key: family, value: hash) in _notoSansJpFiles.entries) {
    final bytes = await _cachedFont(hash);
    await (FontLoader(
      family,
    )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
  }
}

Future<Uint8List> _cachedFont(String hash) async {
  final file = File('.dart_tool/app_fonts/$hash.ttf');
  if (file.existsSync()) {
    final bytes = file.readAsBytesSync();
    if (sha256.convert(bytes).toString() == hash) return bytes;
  }

  // 通信が詰まったときは、CI のジョブを上限まで止めずに落とす
  final bytes = await HttpOverrides.runWithHttpOverrides(
    () => _download(Uri.https('fonts.gstatic.com', '/s/a/$hash.ttf')),
    // テストのバインディングは HTTP をすべて 400 にするので、ここだけ本物の通信にする
    _RealHttpOverrides(),
  ).timeout(const Duration(minutes: 1));
  if (sha256.convert(bytes).toString() != hash) {
    throw StateError('Noto Sans JP のファイルが期待と違う: $hash');
  }

  // テストファイルは並行に走るので、書きかけのファイルを別のテストに読ませない
  final temp = File(
    '${file.path}.${pid}_${DateTime.now().microsecondsSinceEpoch}',
  );
  await temp.parent.create(recursive: true);
  try {
    await temp.writeAsBytes(bytes);
    await temp.rename(file.path);
  } finally {
    if (temp.existsSync()) temp.deleteSync();
  }
  return bytes;
}

Future<Uint8List> _download(Uri uri) async {
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 30)
    ..findProxy = HttpClient.findProxyFromEnvironment;
  try {
    final response = await (await client.getUrl(uri)).close();
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('${response.statusCode}', uri: uri);
    }
    final builder = BytesBuilder(copy: false);
    await response.forEach(builder.add);
    return builder.takeBytes();
  } finally {
    client.close();
  }
}

class _RealHttpOverrides extends HttpOverrides {}
