import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'licenses_provider.g.dart';

@riverpod
Future<Map<String, List<LicenseParagraph>>> licenses(Ref ref) async {
  final licenses = <String, List<LicenseParagraph>>{};

  await for (final entry in LicenseRegistry.licenses) {
    for (final package in entry.packages) {
      licenses.putIfAbsent(package, () => []).addAll(entry.paragraphs);
    }
  }

  return licenses;
}
