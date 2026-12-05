import 'package:flutter/foundation.dart';
import 'package:nocsis/features/licenses/license_paragraphs.dart';
import 'package:nocsis/features/licenses/package_licenses.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'licenses_provider.g.dart';

/// パッケージ名の順に並べる
@riverpod
Future<List<PackageLicenses>> licenses(Ref ref) async {
  final licenses = <String, List<List<LicenseParagraph>>>{};

  await for (final entry in LicenseRegistry.licenses) {
    final paragraphs = switch (entry) {
      LicenseEntryWithLineBreaks(:final text) => licenseParagraphs(text),
      _ => entry.paragraphs.toList(),
    };
    for (final package in entry.packages) {
      licenses.putIfAbsent(package, () => []).add(paragraphs);
    }
  }

  final names = licenses.keys.toList()
    ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

  return [
    for (final name in names)
      PackageLicenses(name: name, licenses: licenses[name]!),
  ];
}
