import 'package:flutter/widgets.dart';

bool isValidMemberName(String name) {
  final trimmed = name.trim();
  return trimmed.isNotEmpty && trimmed.characters.length <= 50;
}
