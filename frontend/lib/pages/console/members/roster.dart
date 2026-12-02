import 'dart:math';

import 'package:nocsis/pages/console/members/member_name.dart';

/// 名簿の1行。[line] は、名簿の何行目か (1から数え、空の行も数える)
typedef RosterRow = ({int line, List<String> cells});

/// 貼り付けた名簿や CSV を行と欄に分ける。表計算ソフトからコピーした名簿はタブ区切りなので、
/// タブがあればタブで、なければカンマで分ける。空の行は飛ばすが、行の数には入れる。
///
/// `"` で囲んだ欄の中の区切り・改行と、`""` (`"` そのもの) を扱う。
/// 囲みの中の改行で行を分けないよう、行と欄を1回の走査で分ける
List<RosterRow> parseRoster(String text) {
  final normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final delimiter = normalized.contains('\t') ? '\t' : ',';

  final rows = <RosterRow>[];
  var line = 0;
  var cells = <String>[];
  final cell = StringBuffer();
  var quoted = false;

  void endCell() {
    cells.add(cell.toString().trim());
    cell.clear();
  }

  void endRow() {
    endCell();
    line++;
    if (cells.any((c) => c.isNotEmpty)) rows.add((line: line, cells: cells));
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

/// 1行目を見出しとした名簿
class Roster {
  /// 1行目の見出し。列の数だけある (空の見出しもある)
  final List<String> headings;

  /// 2行目からの行
  final List<RosterRow> rows;

  const Roster({required this.headings, required this.rows});

  /// 1行目を見出しとして読む。何も無ければ null
  static Roster? read(String text) {
    final rows = parseRoster(text);
    if (rows.isEmpty) return null;
    final columns = rows.map((row) => row.cells.length).reduce(max);
    return Roster(
      headings: [
        for (var column = 0; column < columns; column++)
          column < rows.first.cells.length ? rows.first.cells[column] : '',
      ],
      rows: rows.skip(1).toList(),
    );
  }

  /// 見出しが [names] のどれかと同じ、いちばん左の列。無ければ null
  int? find(Iterable<String> names) {
    final index = headings.indexWhere(names.contains);
    return index < 0 ? null : index;
  }

  /// 選ぶときに見せる列の名前。見出しが空なら何列目かで言う
  String label(int column) =>
      headings[column].isEmpty ? '列 ${column + 1}' : headings[column];

  static String cell(RosterRow row, int column) =>
      column < row.cells.length ? row.cells[column] : '';
}

/// 名前の列として初めから選んでおく見出し
const rosterNameHeadings = ['名前', '氏名'];

/// 名前として受け付けられない行があれば、その名前を返す
String? firstInvalidName(List<String> names) =>
    names.where((name) => !isValidMemberName(name)).firstOrNull;
