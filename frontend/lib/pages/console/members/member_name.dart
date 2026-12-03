import 'package:flutter/widgets.dart';

/// backend の名前のスキーマと同じ条件。50文字までで、結合文字を重ねて1文字に見せた長い名前は弾く
bool isValidMemberName(String name) {
  final trimmed = name.trim();
  return trimmed.isNotEmpty &&
      trimmed.characters.length <= 50 &&
      trimmed.length <= 500;
}
