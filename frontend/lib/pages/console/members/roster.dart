import 'package:nocsis/pages/console/members/member_name.dart';

/// 貼り付けた名簿や CSV を表にする。Excel からコピーした名簿はタブ区切りなので、
/// タブがあればタブで、なければカンマで分ける。空の行は飛ばす。
///
/// `"` で囲んだ欄の中の区切り・改行と、`""` (`"` そのもの) を扱う。
/// 囲みの中の改行で行を分けないよう、行と欄を1回の走査で分ける
List<List<String>> parseRoster(String text) {
  final normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final delimiter = normalized.contains('\t') ? '\t' : ',';

  final rows = <List<String>>[];
  var cells = <String>[];
  final cell = StringBuffer();
  var quoted = false;

  void endCell() {
    cells.add(cell.toString().trim());
    cell.clear();
  }

  void endRow() {
    endCell();
    if (cells.any((c) => c.isNotEmpty)) rows.add(cells);
    cells = [];
  }

  for (var i = 0; i < normalized.length; i++) {
    final char = normalized[i];
    if (quoted) {
      if (char == '"' &&
          i + 1 < normalized.length &&
          normalized[i + 1] == '"') {
        cell.write('"');
        i++;
      } else if (char == '"') {
        quoted = false;
      } else {
        cell.write(char);
      }
    } else if (char == '"' && cell.toString().trim().isEmpty) {
      // 区切りの後の空白は囲みの外なので捨てる
      cell.clear();
      quoted = true;
    } else if (char == delimiter) {
      endCell();
    } else if (char == '\n') {
      endRow();
    } else {
      cell.write(char);
    }
  }
  endRow();

  return rows;
}

const _nameHeaders = {'氏名', '名前', '生徒名', 'name'};

/// 最初に選んでおく、名前の列と見出しの扱い
({int column, bool hasHeader}) guessRosterLayout(List<List<String>> rows) {
  if (rows.isEmpty) return (column: 0, hasHeader: false);

  final header = rows.first;
  final named = header.indexWhere(
    (cell) => _nameHeaders.contains(cell.toLowerCase()),
  );
  if (named >= 0) return (column: named, hasHeader: true);

  // 見出しが無ければ、番号ではない最初の列を名前とみなす
  final columns = rows.map((row) => row.length).reduce((a, b) => a > b ? a : b);
  for (var column = 0; column < columns; column++) {
    final isNumbers = rows.every(
      (row) => column >= row.length || _isNumber(row[column]),
    );
    if (!isNumbers) return (column: column, hasHeader: false);
  }
  return (column: 0, hasHeader: false);
}

/// 学校の名簿は番号が全角のこともある
bool _isNumber(String cell) => RegExp(r'^[0-9０-９]+$').hasMatch(cell);

/// 名簿から、名前の列を上から順に取り出す。空の欄は飛ばす
List<String> rosterNames(
  List<List<String>> rows, {
  required int column,
  required bool hasHeader,
}) => [
  for (final row in rows.skip(hasHeader ? 1 : 0))
    if (column < row.length && row[column].trim().isNotEmpty)
      row[column].trim(),
];

/// 名前として受け付けられない行があれば、その名前を返す
String? firstInvalidName(List<String> names) =>
    names.where((name) => !isValidMemberName(name)).firstOrNull;
