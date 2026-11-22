import 'package:nocsis/pages/console/members/member_name.dart';

/// 貼り付けた名簿や CSV を表にする。Excel からコピーした名簿はタブ区切りなので、
/// タブがあればタブで、なければカンマで分ける。空の行は飛ばす
List<List<String>> parseRoster(String text) {
  final lines = text
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .split('\n')
      .where((line) => line.trim().isNotEmpty)
      .toList();
  final delimiter = lines.any((line) => line.contains('\t')) ? '\t' : ',';

  return [for (final line in lines) _splitLine(line, delimiter)];
}

/// `"` で囲んだ欄の中の区切りと、`""` (`"` そのもの) を扱う
List<String> _splitLine(String line, String delimiter) {
  final cells = <String>[];
  final cell = StringBuffer();
  var quoted = false;

  for (var i = 0; i < line.length; i++) {
    final char = line[i];
    if (quoted) {
      if (char == '"' && i + 1 < line.length && line[i + 1] == '"') {
        cell.write('"');
        i++;
      } else if (char == '"') {
        quoted = false;
      } else {
        cell.write(char);
      }
    } else if (char == '"' && cell.isEmpty) {
      quoted = true;
    } else if (char == delimiter) {
      cells.add(cell.toString().trim());
      cell.clear();
    } else {
      cell.write(char);
    }
  }
  cells.add(cell.toString().trim());

  return cells;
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
      (row) => column >= row.length || int.tryParse(row[column]) != null,
    );
    if (!isNumbers) return (column: column, hasHeader: false);
  }
  return (column: 0, hasHeader: false);
}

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
