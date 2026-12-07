import 'package:flutter_test/flutter_test.dart';
import 'package:nocsis/features/console/displays/register/code_scanner.dart';

void main() {
  test('登録の URL からコードを取り出す。ドメインは問わない', () {
    expect(
      CodeScanner.codeOf('https://nocsis.app/display/register?code=482915'),
      '482915',
    );
    expect(
      CodeScanner.codeOf(
        'https://nocsis-development.web.app/display/register?code=482915',
      ),
      '482915',
    );
  });

  for (final (name, raw) in [
    ('壊れた %エンコード', 'https://nocsis.app/display/register?code=%FF'),
    ('登録でない URL', 'https://nocsis.app/display?code=482915'),
    ('6桁でないコード', 'https://nocsis.app/display/register?code=48291'),
    ('URL でない文字', '482915'),
  ]) {
    test('$nameからは取り出さない', () {
      expect(CodeScanner.codeOf(raw), isNull);
    });
  }
}
