import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/routes/dialog_page.dart';
import 'package:nocsis/themes/app.dart';

/// URL を持つダイアログを、何も無い親の画面の上に開く。ダイアログだけをゴールデンで撮るため
Future<void> pumpDialogRoute(
  WidgetTester tester, {
  required Size size,
  required List<Override> overrides,
  required Widget dialog,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final router = GoRouter(
    initialLocation: '/dialog',
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => const Scaffold(),
        routes: [
          GoRoute(
            path: 'dialog',
            pageBuilder: (context, state) => DialogPage(
              key: state.pageKey,
              goParent: (context) => context.go('/'),
              child: dialog,
            ),
          ),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      retry: (_, _) => null,
      child: MaterialApp.router(
        debugShowCheckedModeBanner: false,
        theme: lightTheme,
        routerConfig: router,
      ),
    ),
  );
  await tester.pumpAndSettle();
}
