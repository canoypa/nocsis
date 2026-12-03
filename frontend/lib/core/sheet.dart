import 'dart:math';

import 'package:csv/csv.dart';

/// 表の1行。[line] は、表の何行目か (1から数え、空の行も数える)
typedef SheetRow = ({int line, List<String> cells});

/// 貼り付けた表や CSV を行と欄に分ける。表計算ソフトからコピーした表はタブ区切りなので、
/// 1行目 (見出し) にタブがあればタブで、なければカンマで分ける。
/// 欄の中にタブがあっても区切りを変えないよう、見出しだけを見る。空の行は飛ばすが、行の数には入れる
List<SheetRow> parseSheet(String text) {
  final heading = text
      .split(RegExp(r'\r\n|\r|\n'))
      .firstWhere((line) => line.trim().isNotEmpty, orElse: () => '');
  final codec = Csv(
    fieldDelimiter: heading.contains('\t') ? '\t' : ',',
    skipEmptyLines: false,
  );

  return [
    for (final (index, row) in codec.decode(text).indexed)
      if (row.map((cell) => '$cell'.trim()).toList() case final cells
          when cells.any((cell) => cell.isNotEmpty))
        (line: index + 1, cells: cells),
  ];
}

/// 1行目を見出しとした表
class Sheet {
  /// 1行目の見出し。列の数だけある (空の見出しもある)
  final List<String> headings;

  /// 2行目からの行
  final List<SheetRow> rows;

  const Sheet({required this.headings, required this.rows});

  /// 1行目を見出しとして読む。何も無ければ null
  static Sheet? read(String text) {
    final rows = parseSheet(text);
    if (rows.isEmpty) return null;
    final columns = rows.map((row) => row.cells.length).reduce(max);
    return Sheet(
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

  static String cell(SheetRow row, int column) =>
      column < row.cells.length ? row.cells[column] : '';
}

/// 名前の列として初めから選んでおく見出し
const sheetNameHeadings = ['名前', '氏名'];
