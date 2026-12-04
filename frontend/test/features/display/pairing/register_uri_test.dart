import 'package:flutter_test/flutter_test.dart';
import 'package:nocsis/features/display/pairing/register_uri.dart';

void main() {
  test('登録画面のルートに、このページと同じオリジンでコードを付けて開く', () {
    final uri = registerUri('ab 12');

    expect(uri.scheme, Uri.base.scheme);
    expect(uri.authority, Uri.base.authority);
    expect(uri.path, '/display/register');
    expect(uri.queryParameters, {'code': 'ab 12'});
  });
}
