import 'package:csv/csv.dart';

/// 表の1行。[line] は、表の何行目か (1から数え、空の行も数える)。
/// [values] は見出しをキーにした値で、見出しのある列はすべて入る (欄が無ければ空)
typedef SheetRow = ({int line, Map<String, String> values});

/// 1行目を見出しとした表
typedef Sheet = ({List<String> headings, List<SheetRow> rows});

/// 貼り付けた表や CSV を読み、1行目を見出しとして、2行目からを見出しをキーにした値で返す。
/// 区切りは [delimiter] で渡す。表計算ソフトから貼り付けた表はタブ、CSV ファイルはカンマと、
/// 出どころで決まるので、中身から推し量らない。分からなければ null で、パッケージが判定する。
/// 何も書かれていなければ、見出しも行も無い。
/// 空の行は飛ばすが、行の数には入れる。`"` の中の改行は行を分けないので、
/// 何行目かは表計算ソフトの行の番号と同じになる。
/// 見出しの無い列は読まず、同じ見出しが複数あれば左の列を使う
Sheet parseSheet(String text, {String? delimiter}) {
  // パッケージは Excel が先頭に書く区切りの指定 (sep=,) の行を読み飛ばすので、その行も数える
  final first = RegExp(r'^\uFEFF?sep=').hasMatch(text) ? 2 : 1;
  final records = [
    for (final (index, row) in Csv(
      fieldDelimiter: delimiter ?? ',',
      autoDetect: delimiter == null,
      skipEmptyLines: false,
    ).decode(text).indexed)
      if (row.map((cell) => '$cell'.trim()).toList() case final cells
          when cells.any((cell) => cell.isNotEmpty))
        (line: index + first, cells: cells),
  ];
  if (records.isEmpty) return (headings: const [], rows: const []);

  final headings = records.first.cells;
  // 右の列から入れ、同じ見出しは左の列で上書きする
  final columns = headings.indexed.toList().reversed;
  return (
    headings: headings,
    rows: [
      for (final record in records.skip(1))
        (
          line: record.line,
          values: {
            for (final (column, heading) in columns)
              if (heading.isNotEmpty)
                heading: column < record.cells.length
                    ? record.cells[column]
                    : '',
          },
        ),
    ],
  );
}
