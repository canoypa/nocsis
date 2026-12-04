import 'package:flutter_test/flutter_test.dart';
import 'package:nocsis/features/display/pairing/register_uri.dart';

void main() {
  test('登録画面のルートに、開いているページと同じオリジンでコードを付けて開く', () {
    final uri = registerUri(
      'ab 12',
      base: Uri.parse('https://example.com:8080/display?x=1'),
    );

    expect(
      uri.toString(),
      'https://example.com:8080/display/register?code=ab+12',
    );
  });
}
