import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/themes/app.dart';

String _cssColor(String css, String name) {
  final match = RegExp('--$name: (#[0-9a-f]{6});').firstMatch(css);
  if (match == null) fail('index.html に --$name がありません。');
  return match.group(1)!;
}

String _hex(Color color) =>
    '#${(color.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0')}';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final html = File('web/index.html').readAsStringSync();
  const lightQuery = '@media (prefers-color-scheme: light)';
  final lightStart = html.indexOf(lightQuery);
  if (lightStart == -1) throw StateError('index.html に $lightQuery がありません。');

  final cssByMode = {
    ThemeMode.dark: html.substring(0, lightStart),
    ThemeMode.light: html.substring(lightStart),
  };

  for (final MapEntry(key: mode, value: css) in cssByMode.entries) {
    final colorScheme =
        (mode == ThemeMode.dark ? darkTheme : lightTheme).colorScheme;

    group('読み込み中の画面の色がアプリのテーマと同じ ($mode)', () {
      test('primary', () {
        expect(_cssColor(css, 'primary'), _hex(colorScheme.primary));
      });

      test('surface', () {
        expect(_cssColor(css, 'surface'), _hex(colorScheme.surface));
      });
    });
  }
}
