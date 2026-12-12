import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/notice_text.dart';
import 'package:nocsis/components/problem_notice.dart';
import 'package:nocsis/features/licenses/page.dart';

void main() {
  tearDown(LicenseRegistry.reset);

  void registerLicenses() {
    // 本物の LicenseRegistry もファイルを読みながら少しずつ流す
    LicenseRegistry.addLicense(() async* {
      for (final package in ['package_c', 'package_a', 'package_b']) {
        await Future<void>.delayed(const Duration(seconds: 1));
        yield LicenseEntryWithLineBreaks([package], '$package の条文');
      }
      yield LicenseEntryWithLineBreaks(['package_a'], 'package_a の2つ目の条文');
    });
  }

  Future<GoRouter> pumpPage(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    registerLicenses();

    final router = GoRouter(
      initialLocation: '/licenses',
      routes: [
        GoRoute(
          path: '/licenses',
          builder: (_, state) =>
              LicensesPage(package: state.uri.queryParameters['package']),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(child: MaterialApp.router(routerConfig: router)),
    );
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.pumpAndSettle();
    return router;
  }

  double topOf(WidgetTester tester, String text) =>
      tester.getTopLeft(find.text(text)).dy;

  testWidgets('登録されたパッケージを名前の順に並べる', (tester) async {
    await pumpPage(tester, const Size(400, 800));

    expect(topOf(tester, 'package_a'), lessThan(topOf(tester, 'package_b')));
    expect(topOf(tester, 'package_b'), lessThan(topOf(tester, 'package_c')));
  });

  testWidgets('名前で絞り込む', (tester) async {
    await pumpPage(tester, const Size(400, 800));

    await tester.enterText(find.byType(SearchBar), 'GE_B');
    await tester.pump();

    expect(find.text('package_a'), findsNothing);
    expect(find.text('package_b'), findsOneWidget);
    expect(find.text('package_c'), findsNothing);
  });

  testWidgets('一致するパッケージが無ければそう出す', (tester) async {
    await pumpPage(tester, const Size(400, 800));

    await tester.enterText(find.byType(SearchBar), 'nothing');
    await tester.pump();

    expect(find.text('一致するパッケージはありません。'), findsOneWidget);
  });

  testWidgets('狭い幅では、押したパッケージの全文に移り、戻ると一覧に戻る', (tester) async {
    final router = await pumpPage(tester, const Size(400, 800));

    await tester.tap(find.text('package_a'));
    await tester.pumpAndSettle();

    expect(router.state.uri.queryParameters['package'], 'package_a');
    expect(find.text('package_a の条文'), findsOneWidget);
    expect(find.text('package_a の2つ目の条文'), findsOneWidget);
    expect(find.text('ライセンス 2 件'), findsOneWidget);
    expect(find.text('package_b'), findsNothing);

    await tester.tap(find.byTooltip('戻る'));
    await tester.pumpAndSettle();

    expect(find.text('package_b'), findsOneWidget);
    expect(find.text('package_a の条文'), findsNothing);
  });

  testWidgets('狭い幅では、端末の戻る操作で全文から一覧に戻る', (tester) async {
    final router = await pumpPage(tester, const Size(400, 800));

    await tester.tap(find.text('package_a'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(router.state.uri.queryParameters, isEmpty);
    expect(find.text('package_b'), findsOneWidget);
  });

  testWidgets('広い幅では、一覧の横に、押したパッケージの全文を出す', (tester) async {
    await pumpPage(tester, const Size(1280, 800));

    expect(find.text('パッケージが選択されていません。'), findsOneWidget);

    await tester.tap(find.text('package_b'));
    await tester.pumpAndSettle();

    expect(find.text('package_b の条文'), findsOneWidget);
    expect(find.text('package_a'), findsOneWidget);
    expect(
      tester.widget<ListTile>(find.widgetWithText(ListTile, 'package_b')),
      isA<ListTile>().having((tile) => tile.selected, 'selected', isTrue),
    );
  });

  testWidgets('読み込む間も、URL のパッケージ名を出す', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    registerLicenses();

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: LicensesPage(package: 'package_b')),
      ),
    );
    await tester.pump();

    expect(find.text('package_b'), findsOneWidget);
    expect(find.text('package_b の条文'), findsNothing);

    // 読み終えるまで流してから閉じる
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
  });

  testWidgets('広い幅で選び直すと、前の全文が消えてから次の全文に入れ替わる', (tester) async {
    final router = await pumpPage(tester, const Size(1280, 800));
    router.go('/licenses?package=package_a');
    await tester.pumpAndSettle();

    await tester.tap(find.text('package_b'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('package_a の条文'), findsOneWidget);
    final fades = tester.widgetList<FadeTransition>(
      find.ancestor(
        of: find.text('package_b の条文'),
        matching: find.byType(FadeTransition),
      ),
    );
    expect(fades.fold(1.0, (opacity, f) => opacity * f.opacity.value), 0);

    await tester.pumpAndSettle();

    expect(find.text('package_a の条文'), findsNothing);
    expect(find.text('package_b の条文'), findsOneWidget);
  });

  testWidgets('URL のパッケージが無ければそう出す', (tester) async {
    final router = await pumpPage(tester, const Size(1280, 800));

    router.go('/licenses?package=unknown');
    await tester.pumpAndSettle();

    expect(find.text('パッケージが見つかりません。'), findsOneWidget);
  });

  testWidgets('読み込めなければそう出す', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    LicenseRegistry.addLicense(() async* {
      throw Exception('読めない');
    });

    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: LicensesPage())),
    );
    // 読み直しを待たずに出す
    await tester.pump(const Duration(milliseconds: 100));

    expect(
      find.widgetWithText(NoticeText, unexpectedProblemMessage),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox());
  });

  group('広い幅で読み込めなければ、全文の側にだけ出す', () {
    for (final (name, package) in [
      ('パッケージを選んでいないとき', null),
      ('パッケージを選んだとき', 'package_a'),
    ]) {
      testWidgets(name, (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        LicenseRegistry.addLicense(() async* {
          throw Exception('読めない');
        });

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(home: LicensesPage(package: package)),
          ),
        );
        // 読み直しを待たずに出す
        await tester.pump(const Duration(milliseconds: 100));
        // 広い幅では、未選択から失敗に入れ替わる動きを終わらせる
        await tester.pumpAndSettle();

        expect(
          find.widgetWithText(NoticeText, unexpectedProblemMessage),
          findsOneWidget,
        );
        expect(find.text('パッケージが選択されていません。'), findsNothing);

        await tester.pumpWidget(const SizedBox());
      });
    }
  });

  group('スクロールしたときのアプリバー', () {
    Future<Material> appBarAfterScroll(
      WidgetTester tester, {
      required Size size,
      required String location,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      LicenseRegistry.addLicense(() async* {
        for (var i = 0; i < 40; i++) {
          yield LicenseEntryWithLineBreaks([
            'package_$i',
          ], List.filled(40, 'package_$i の条文').join('\n\n'));
        }
      });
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
        ProviderScope(child: MaterialApp.router(routerConfig: router)),
      );
      await tester.pumpAndSettle();

      await tester.drag(find.byType(ListView).last, const Offset(0, -400));
      await tester.pumpAndSettle();

      return tester.widget<Material>(
        find
            .descendant(
              of: find.byType(AppBar),
              matching: find.byType(Material),
            )
            .first,
      );
    }

    testWidgets('狭い幅の一覧は、検索ボックスの下で流れるので色を変えない', (tester) async {
      final appBar = await appBarAfterScroll(
        tester,
        size: const Size(400, 800),
        location: '/licenses',
      );

      expect(appBar.color, ThemeData().colorScheme.surface);
      expect(appBar.elevation, 0);
    });

    testWidgets('狭い幅の全文は、アプリバーの下をくぐるので色を変える', (tester) async {
      final appBar = await appBarAfterScroll(
        tester,
        size: const Size(400, 800),
        location: '/licenses?package=package_1',
      );

      expect(appBar.color, isNot(ThemeData().colorScheme.surface));
      expect(appBar.elevation, greaterThan(0));
    });

    testWidgets('広い幅は、ペインの中で流れるので色を変えない', (tester) async {
      final appBar = await appBarAfterScroll(
        tester,
        size: const Size(1280, 800),
        location: '/licenses?package=package_1',
      );

      expect(appBar.color, ThemeData().colorScheme.surfaceContainer);
      expect(appBar.elevation, 0);
    });
  });
}
