import 'package:flutter_test/flutter_test.dart';
import 'package:nocsis/pages/console/members/member_name.dart';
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

    test('欄の中にタブがあっても、見出しにタブが無ければカンマで分ける', () {
      expect(cells('名前,備考\n生徒 一郎,"A\tB"'), [
        ['名前', '備考'],
        ['生徒 一郎', 'A\tB'],
      ]);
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
    test('1行目を見出しにし、見出しの無い列は空の見出しにする', () {
      final roster = Roster.read('番号,氏名\n1,生徒 一郎,備考')!;

      expect(roster.headings, ['番号', '氏名', '']);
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

  test('名前は見た目で50文字まで', () {
    expect(isValidMemberName('あ' * 50), isTrue);
    expect(isValidMemberName('あ' * 51), isFalse);
    expect(isValidMemberName('👨‍👩‍👧' * 50), isTrue);
  });

  test('結合文字を重ねた長すぎる名前は受け付けない', () {
    expect(isValidMemberName('a${'\u0301' * 500}'), isFalse);
  });
}
