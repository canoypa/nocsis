import 'package:flutter_test/flutter_test.dart';
import 'package:nocsis/core/member_name.dart';
import 'package:nocsis/core/sheet.dart';

void main() {
  group('parseSheet', () {
    List<List<String>> cells(String text) => [
      for (final row in parseSheet(text)) row.cells,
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
        [for (final row in parseSheet('a\n\nb\n"c\nd"\ne')) row.line],
        [1, 3, 4, 5],
      );
    });

    test('欄の中にタブがあっても、見出しにタブが無ければカンマで分ける', () {
      expect(cells('名前,備考\n生徒 一郎,"A\tB"'), [
        ['名前', '備考'],
        ['生徒 一郎', 'A\tB'],
      ]);
    });

    test('表計算ソフトからコピーした表はタブで分ける', () {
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

    test('何も書かれていなければ、行は無い', () {
      expect(parseSheet('\n\n'), isEmpty);
    });

    test('" で囲んだ欄の中の改行は、行の区切りにしない', () {
      expect(cells('1,生徒 一郎,"備考\n続き"\n2,生徒 二郎,'), [
        ['1', '生徒 一郎', '備考\n続き'],
        ['2', '生徒 二郎', ''],
      ]);
    });
  });

  test('名前は見た目で50文字まで', () {
    expect(isValidMemberName('あ' * 50), isTrue);
    expect(isValidMemberName('あ' * 51), isFalse);
    expect(isValidMemberName('👨‍👩‍👧' * 50), isTrue);
  });

  test('結合文字を重ねた長すぎる名前は受け付けない', () {
    expect(isValidMemberName('a${'\u0301' * 500}'), isFalse);
  });
}
