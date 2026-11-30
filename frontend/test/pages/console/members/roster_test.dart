import 'package:flutter_test/flutter_test.dart';
import 'package:nocsis/pages/console/members/roster.dart';

void main() {
  group('parseRoster', () {
    test('カンマで分け、空の行を飛ばす', () {
      expect(parseRoster('番号,氏名\r\n1,生徒 一郎\n\n2,生徒 二郎\n'), [
        ['番号', '氏名'],
        ['1', '生徒 一郎'],
        ['2', '生徒 二郎'],
      ]);
    });

    test('Excel から貼り付けた名簿はタブで分ける', () {
      expect(parseRoster('1\t生徒, 一郎\n2\t生徒 二郎'), [
        ['1', '生徒, 一郎'],
        ['2', '生徒 二郎'],
      ]);
    });

    test('" で囲んだ欄の中のカンマと "" を扱う', () {
      expect(parseRoster('1,"生徒, ""一郎"""'), [
        ['1', '生徒, "一郎"'],
      ]);
    });

    test('" で囲んだ欄の中の改行は、行の区切りにしない', () {
      expect(parseRoster('1,生徒 一郎,"備考\n続き"\n2,生徒 二郎,'), [
        ['1', '生徒 一郎', '備考\n続き'],
        ['2', '生徒 二郎', ''],
      ]);
    });

    test('区切りの後の空白に続く " も、囲みとして扱う', () {
      expect(parseRoster('1, "生徒, 一郎"'), [
        ['1', '生徒, 一郎'],
      ]);
    });
  });

  group('guessRosterLayout', () {
    test('見出しに「氏名」があれば、その列と見出しありを選ぶ', () {
      final rows = parseRoster('番号,ふりがな,氏名\n1,いちろう,一郎');

      expect(guessRosterLayout(rows), (column: 2, hasHeader: true));
    });

    test('見出しが無ければ、番号ではない最初の列を選ぶ', () {
      final rows = parseRoster('1,生徒 一郎\n2,生徒 二郎');

      expect(guessRosterLayout(rows), (column: 1, hasHeader: false));
    });

    test('全角の数字の列も番号とみなす', () {
      final rows = parseRoster('１\t生徒 一郎\n２\t生徒 二郎');

      expect(guessRosterLayout(rows), (column: 1, hasHeader: false));
    });
  });

  test('rosterNames は見出しと空の欄を除いて、上から順に返す', () {
    final rows = parseRoster('番号,氏名\n1,生徒 一郎\n2,\n3,生徒 三郎');

    expect(rosterNames(rows, column: 1, hasHeader: true), ['生徒 一郎', '生徒 三郎']);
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
