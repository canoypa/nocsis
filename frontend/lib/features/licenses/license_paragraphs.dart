import 'package:flutter/foundation.dart';

/// 行頭がこれなら箇条の始まり。`*`・`-`・`•`、`1.`・`1.1.`・`1)`、`(a)`・`(1)`、`a.`・`a)`
final _listMarker = RegExp(
  r'^(?:[*\-•]|\d+(?:\.\d+)*[.)]|\([a-z0-9]+\)|[a-z][.)])\s',
);

/// 字下げの深さは、全文でいちばん浅い行からの空白 4 つを 1 段として、この段までにする
const _maxIndent = 2;

/// 行を折り返して書かれた全文を段落に分ける。空行と箇条の始まりで段落を分け、
/// それ以外の行は前の行の続きとしてつなぐ。
///
/// Flutter の [LicenseEntryWithLineBreaks.paragraphs] は字下げが変わるたびに段落を分けるので、
/// 箇条の2行目から字下げが深くなる書き方 (BSD など) だと、文の途中で段落が切れる
List<LicenseParagraph> licenseParagraphs(String text) {
  final lines = text.replaceAll('\t', '        ').split('\n');
  final indents = [
    for (final line in lines)
      if (line.trim().isNotEmpty) line.length - line.trimLeft().length,
  ];
  if (indents.isEmpty) return const [];
  final baseIndent = indents.reduce((a, b) => a < b ? a : b);

  final paragraphs = <LicenseParagraph>[];
  String? current;
  var currentIndent = 0;

  void flush() {
    if (current != null) {
      paragraphs.add(LicenseParagraph(current!, currentIndent));
    }
    current = null;
  }

  for (final line in lines) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) {
      flush();
      continue;
    }
    if (current == null || _listMarker.hasMatch(trimmed)) {
      flush();
      final spaces = line.length - line.trimLeft().length - baseIndent;
      current = trimmed;
      currentIndent = ((spaces + 3) ~/ 4).clamp(0, _maxIndent);
    } else {
      current = '$current $trimmed';
    }
  }
  flush();

  return paragraphs;
}
