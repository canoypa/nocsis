import 'package:flutter_test/flutter_test.dart';
import 'package:nocsis/features/console/members/member_name.dart';
import 'package:nocsis/features/console/members/sheet.dart';

void main() {
  group('parseSheet', () {
    /// 見出しと、各行の値を見出しの順に並べたもの
    List<List<String>> table(String text) {
      final sheet = parseSheet(text);
      return [
        sheet.headings,
        for (final row in sheet.rows)
          [for (final heading in sheet.headings) row.values[heading]!],
      ];
    }

    test('カンマで分け、空の行を飛ばす', () {
      expect(table('番号,名前\r\n1,生徒 一郎\n\n2,生徒 二郎\n'), [
        ['番号', '名前'],
        ['1', '生徒 一郎'],
        ['2', '生徒 二郎'],
      ]);
    });

    test('飛ばした空の行も、何行目かに数える', () {
      expect(
        [for (final row in parseSheet('a\n\nb\n"c\nd"\ne').rows) row.line],
        [3, 4, 5],
      );
    });

    test('欄の中にタブがあっても、行にタブが少なければカンマで分ける', () {
      expect(table('名前,備考\n生徒 一郎,"A\tB"'), [
        ['名前', '備考'],
        ['生徒 一郎', 'A\tB'],
      ]);
    });

    test('区切りを渡せば、中身にかかわらずその区切りで分ける', () {
      final sheet = parseSheet(
        '名前\tSlack アカウント\n山田\t@山田 | 3年 | 担任',
        delimiter: '\t',
      );

      expect(sheet.rows.single.values, {
        '名前': '山田',
        'Slack アカウント': '@山田 | 3年 | 担任',
      });
    });

    test('Excel が先頭に書く区切りの指定の行も、何行目かに数える', () {
      expect(
        [for (final row in parseSheet('sep=,\r\n名前\r\n山田').rows) row.line],
        [3],
      );
    });

    test('表計算ソフトからコピーした表はタブで分ける', () {
      expect(table('番号\t名前\n1\t生徒, 一郎\n2\t生徒 二郎'), [
        ['番号', '名前'],
        ['1', '生徒, 一郎'],
        ['2', '生徒 二郎'],
      ]);
    });

    test('" で囲んだ欄の中のカンマと "" を扱う', () {
      expect(table('番号,名前\n1,"生徒, ""一郎"""'), [
        ['番号', '名前'],
        ['1', '生徒, "一郎"'],
      ]);
    });

    test('" で囲んだ欄の中の改行は、行の区切りにしない', () {
      expect(table('番号,名前,備考\n1,生徒 一郎,"備考\n続き"\n2,生徒 二郎,'), [
        ['番号', '名前', '備考'],
        ['1', '生徒 一郎', '備考\n続き'],
        ['2', '生徒 二郎', ''],
      ]);
    });

    test('欄が足りない行は空にし、見出しの無い列は読まない', () {
      final sheet = parseSheet('番号,名前\n1\n2,生徒 二郎,備考');

      expect(
        [for (final row in sheet.rows) row.values],
        [
          {'番号': '1', '名前': ''},
          {'番号': '2', '名前': '生徒 二郎'},
        ],
      );
    });

    test('同じ見出しが複数あれば、左の列を使う', () {
      final sheet = parseSheet('名前,名前\n生徒 一郎,生徒 二郎');

      expect(sheet.rows.single.values, {'名前': '生徒 一郎'});
    });

    test('何も書かれていなければ、見出しも行も無い', () {
      final sheet = parseSheet('\n\n');

      expect(sheet.headings, isEmpty);
      expect(sheet.rows, isEmpty);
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
