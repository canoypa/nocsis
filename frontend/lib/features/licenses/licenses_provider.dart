import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'licenses_provider.g.dart';

@riverpod
Stream<Map<String, List<LicenseParagraph>>> licenses(Ref ref) async* {
  Map<String, List<LicenseParagraph>> licenses = {};

  await for (final entry in LicenseRegistry.licenses) {
    for (final package in entry.packages) {
      licenses.putIfAbsent(package, () => []).addAll(entry.paragraphs);
    }

    yield licenses;
  }
}
