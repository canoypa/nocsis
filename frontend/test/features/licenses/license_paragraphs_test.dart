import 'package:flutter_test/flutter_test.dart';
import 'package:nocsis/features/licenses/license_paragraphs.dart';

List<(String, int)> parse(String text) => [
  for (final p in licenseParagraphs(text)) (p.text, p.indent),
];

void main() {
  test('空行で段落を分け、折り返した行はつなぐ', () {
    expect(parse('Copyright 2013\n\nRedistribution and use\nare permitted.'), [
      ('Copyright 2013', 0),
      ('Redistribution and use are permitted.', 0),
    ]);
  });

  test('箇条は印で分け、2行目から字下げが深くても同じ箇条につなぐ', () {
    const text = '''
Conditions:

    * Redistributions of source code must retain the above copyright
      notice, this list of conditions and the following disclaimer.
    * Redistributions in binary form must reproduce the above
      copyright notice.''';

    expect(parse(text), [
      ('Conditions:', 0),
      (
        'Redistributions of source code must retain the above copyright '
            'notice, this list of conditions and the following disclaimer.',
        1,
      ).withMarker('* '),
      (
        'Redistributions in binary form must reproduce the above copyright notice.',
        1,
      ).withMarker('* '),
    ]);
  });

  test('番号の箇条と、その下の深い字下げ', () {
    const text = '''
TERMS

   1. Definitions.

      "License" shall mean the terms
      and conditions.

      (a) You must give''';

    expect(parse(text), [
      ('TERMS', 0),
      ('1. Definitions.', 1),
      ('"License" shall mean the terms and conditions.', 2),
      ('(a) You must give', 2),
    ]);
  });

  test('印に見えても行の途中なら分けない', () {
    expect(parse('see section\n2 of this. And 3. more'), [
      ('see section 2 of this. And 3. more', 0),
    ]);
  });

  test('LicenseParagraph の決まりどおり、前後に空白を残さない', () {
    for (final p in licenseParagraphs('  a  \n\n\tb\t')) {
      expect(p.text, p.text.trim());
    }
  });
}

extension on (String, int) {
  (String, int) withMarker(String marker) => ('$marker${this.$1}', this.$2);
}
