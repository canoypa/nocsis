import 'package:flutter_test/flutter_test.dart';
import 'package:nocsis/pages/console/members/roster.dart';

void main() {
  group('parseRoster', () {
    List<List<String>> cells(String text) => [
      for (final row in parseRoster(text)) row.cells,
    ];

    test('カンマで分け、空の行を飛ばす', () {
      expect(cells('番号,氏名\r\n1,生徒 一郎\n\n2,生徒 二郎\n'), [
        ['番号', '氏名'],
        ['1', '生徒 一郎'],
        ['2', '生徒 二郎'],
      ]);
    });

    test('飛ばした空の行も、何行目かに数える', () {
      expect(
        [for (final row in parseRoster('a\n\nb\n"c\nd"\ne')) row.line],
        [1, 3, 4, 5],
      );
    });

    test('表計算ソフトからコピーした名簿はタブで分ける', () {
      expect(cells('1\t生徒, 一郎\n2\t生徒 二郎'), [
        ['1', '生徒, 一郎'],
        ['2', '生徒 二郎'],
      ]);
    });

    test('" で囲んだ欄の中のカンマと "" を扱う', () {
      expect(cells('1,"生徒, ""一郎"""'), [
        ['1', '生徒, "一郎"'],
      ]);
    });

    test('" で囲んだ欄の中の改行は、行の区切りにしない', () {
      expect(cells('1,生徒 一郎,"備考\n続き"\n2,生徒 二郎,'), [
        ['1', '生徒 一郎', '備考\n続き'],
        ['2', '生徒 二郎', ''],
      ]);
    });

    test('区切りの後の空白に続く " も、囲みとして扱う', () {
      expect(cells('1, "生徒, 一郎"'), [
        ['1', '生徒, 一郎'],
      ]);
    });
  });

  group('Roster', () {
    test('1行目を見出しにし、見出しの無い列にも名前を付ける', () {
      final roster = Roster.read('番号,氏名\n1,生徒 一郎,備考')!;

      expect(roster.headings, ['番号', '氏名', '']);
      expect(roster.label(2), '列 3');
      expect(roster.rows.single.cells, ['1', '生徒 一郎', '備考']);
    });

    test('見出しが合う、いちばん左の列を見つける', () {
      final roster = Roster.read('番号,氏名,名前')!;

      expect(roster.find(rosterNameHeadings), 1);
      expect(roster.find(['ふりがな']), isNull);
    });

    test('何も書かれていなければ null', () {
      expect(Roster.read('\n\n'), isNull);
    });
  });

  test('firstInvalidName は 51文字の名前を返す', () {
    expect(firstInvalidName(['生徒 一郎', 'あ' * 51]), 'あ' * 51);
    expect(firstInvalidName(['👨‍👩‍👧' * 50]), isNull);
  });

  test('firstInvalidName は、結合文字を重ねた長すぎる名前を返す', () {
    final name = 'a${'\u0301' * 500}';

    expect(firstInvalidName([name]), name);
  });
}
