import 'package:csv/csv.dart';

/// 表の1行。[line] は、表の何行目か (1から数え、空の行も数える)
typedef SheetRow = ({int line, List<String> cells});

/// 貼り付けた表や CSV を行と欄に分ける。区切り (カンマ・タブなど) はパッケージが判定する。
/// 空の行は飛ばすが、行の数には入れる。`"` の中の改行は行を分けないので、
/// 何行目かは表計算ソフトの行の番号と同じになる
List<SheetRow> parseSheet(String text) => [
  for (final (index, row) in Csv(skipEmptyLines: false).decode(text).indexed)
    if (row.map((cell) => '$cell'.trim()).toList() case final cells
        when cells.any((cell) => cell.isNotEmpty))
      (line: index + 1, cells: cells),
];
