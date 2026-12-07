import 'package:flutter_test/flutter_test.dart';
import 'package:nocsis/features/console/displays/register/code_scanner.dart';

void main() {
  final base = Uri.parse('https://nocsis.app/');

  test('この Nocsis の登録の URL からコードを取り出す', () {
    expect(
      CodeScanner.codeOf(
        'https://nocsis.app/display/register?code=482915',
        base: base,
      ),
      '482915',
    );
  });

  for (final (name, raw) in [
    ('ほかのサイトの URL', 'https://example.com/display/register?code=482915'),
    ('ほかの環境の URL', 'https://stg.nocsis.app/display/register?code=482915'),
    ('登録でない URL', 'https://nocsis.app/display?code=482915'),
    ('6桁でないコード', 'https://nocsis.app/display/register?code=48291'),
    ('URL でない文字', '482915'),
  ]) {
    test('$nameからは取り出さない', () {
      expect(CodeScanner.codeOf(raw, base: base), isNull);
    });
  }
}
