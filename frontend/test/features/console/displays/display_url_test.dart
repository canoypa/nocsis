import 'package:flutter_test/flutter_test.dart';
import 'package:nocsis/features/console/displays/display_url.dart';

void main() {
  test('https の URL は、ホストとポートとパスだけを出す', () {
    expect(
      typedDisplayUrl(Uri.parse('https://stg.nocsis.app:8443/display')),
      'stg.nocsis.app:8443/display',
    );
  });

  test('http の URL は、ブラウザが補わないのでそのまま出す', () {
    expect(
      typedDisplayUrl(Uri.parse('http://localhost:5000/display')),
      'http://localhost:5000/display',
    );
  });
}
