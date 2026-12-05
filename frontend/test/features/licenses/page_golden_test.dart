// 字形の描き方が OS で違い、macOS で撮った画像は CI の ubuntu と合わない
@TestOn('linux')
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/skeleton.dart';
import 'package:nocsis/features/licenses/page.dart';
import 'package:nocsis/themes/app.dart';

import '../../helpers/app_fonts.dart';

const _mit = '''Copyright (c) 2014 The Authors

Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.''';

const _bsd = '''Copyright 2013 The Authors. All rights reserved.

Redistribution and use in source and binary forms, with or without modification, are permitted provided that the following conditions are met:

    * Redistributions of source code must retain the above copyright notice, this list of conditions and the following disclaimer.
    * Redistributions in binary form must reproduce the above copyright notice, this list of conditions and the following disclaimer in the documentation and/or other materials provided with the distribution.''';

void main() {
  setUpAll(loadAppFonts);
  tearDown(LicenseRegistry.reset);

  void registerLicenses() {
    LicenseRegistry.addLicense(() async* {
      for (final package in [
        'animations',
        'collection',
        'flutter_riverpod',
        'go_router',
        'google_fonts',
        'http',
        'intl',
        'material_symbols_icons',
      ]) {
        yield LicenseEntryWithLineBreaks([package], _bsd);
      }
      yield LicenseEntryWithLineBreaks(['go_router'], _mit);
    });
  }

  Future<void> pumpPage(
    WidgetTester tester, {
    required Size size,
    String location = '/licenses',
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final router = GoRouter(
      initialLocation: location,
      routes: [
        GoRoute(
          path: '/licenses',
          builder: (_, state) =>
              LicensesPage(package: state.uri.queryParameters['package']),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp.router(theme: lightTheme, routerConfig: router),
      ),
    );
  }

  // 一覧と全文はそれぞれ読み込みを待つので、パッケージを選んだ URL を開いたときも撮る
  const states = [
    ('list', '/licenses'),
    ('package', '/licenses?package=go_router'),
  ];
  const sizes = {'compact': Size(400, 800), 'expanded': Size(1280, 800)};

  for (final MapEntry(key: name, value: size) in sizes.entries) {
    group(name, () {
      testWidgets('一覧', (tester) async {
        registerLicenses();
        await pumpPage(tester, size: size);
        await tester.pumpAndSettle();

        await expectLater(
          find.byType(LicensesPage),
          matchesGoldenFile('goldens/${name}_list.png'),
        );
      });

      testWidgets('全文', (tester) async {
        registerLicenses();
        await pumpPage(
          tester,
          size: size,
          location: '/licenses?package=go_router',
        );
        await tester.pumpAndSettle();

        await expectLater(
          find.byType(LicensesPage),
          matchesGoldenFile('goldens/${name}_package.png'),
        );
      });

      testWidgets('URL のパッケージが見つからない', (tester) async {
        registerLicenses();
        await pumpPage(
          tester,
          size: size,
          location: '/licenses?package=unknown',
        );
        await tester.pumpAndSettle();

        await expectLater(
          find.byType(LicensesPage),
          matchesGoldenFile('goldens/${name}_not_found.png'),
        );
      });

      testWidgets('一致するパッケージなし', (tester) async {
        registerLicenses();
        await pumpPage(tester, size: size);
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(SearchBar), 'nothing');
        await tester.pumpAndSettle();

        await expectLater(
          find.byType(LicensesPage),
          matchesGoldenFile('goldens/${name}_no_match.png'),
        );
      });

      for (final (state, location) in states) {
        testWidgets('読み込み失敗 ($state)', (tester) async {
          LicenseRegistry.addLicense(() async* {
            throw Exception('読めない');
          });
          await pumpPage(tester, size: size, location: location);
          // 読み直しを待たずに出す
          await tester.pump(const Duration(milliseconds: 100));

          await expectLater(
            find.byType(LicensesPage),
            matchesGoldenFile('goldens/${name}_${state}_error.png'),
          );

          await tester.pumpWidget(const SizedBox());
        });

        testWidgets('読み込み中 ($state)', (tester) async {
          final loaded = Completer<void>();
          LicenseRegistry.addLicense(() async* {
            await loaded.future;
          });
          await pumpPage(tester, size: size, location: location);
          await tester.pump();
          // ignore: avoid_print
          print('DEBUG $name $state texts=${tester.widgetList<Text>(find.byType(Text)).map((t) => t.data).toList()} skeletons=${find.byType(Skeleton).evaluate().length} rich=${tester.widgetList<RichText>(find.byType(RichText)).map((t) => t.text.toPlainText()).toList()}');

          await expectLater(
            find.byType(LicensesPage),
            matchesGoldenFile('goldens/${name}_${state}_loading.png'),
          );

          loaded.complete();
          await tester.pumpWidget(const SizedBox());
        });
      }
    });
  }
}
