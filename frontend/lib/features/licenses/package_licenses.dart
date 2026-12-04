import 'package:flutter/foundation.dart';

/// 1つのパッケージと、それに付いたライセンスの全文。1つのパッケージに複数のライセンスが付くことがある
class PackageLicenses {
  final String name;
  final List<List<LicenseParagraph>> licenses;

  const PackageLicenses({required this.name, required this.licenses});
}
