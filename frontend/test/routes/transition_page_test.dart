import 'package:animations/animations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/routes/transition_page.dart';

void main() {
  /// [below] の画面の上に [above] の画面を重ね、動きの途中で止める
  Future<void> pumpHalfway(
    WidgetTester tester, {
    required PageTransition below,
    required PageTransition above,
  }) async {
    var pages = <Page<void>>[
      TransitionPage(
        key: const ValueKey('below'),
        transition: below,
        child: const Text('下'),
      ),
    ];
    late StateSetter setPages;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            setPages = setState;
            return Navigator(pages: pages, onDidRemovePage: (_) {});
          },
        ),
      ),
    );

    setPages(
      () => pages = [
        ...pages,
        TransitionPage(
          key: const ValueKey('above'),
          transition: above,
          child: const Text('上'),
        ),
      ],
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
  }

  Finder movedBy<T>(String text) =>
      find.ancestor(of: find.text(text), matching: find.byType(T));

  testWidgets('ナビの画面は、前の画面が消えてから現れる', (tester) async {
    await pumpHalfway(tester, below: .topLevel, above: .topLevel);

    expect(movedBy<FadeThroughTransition>('上'), findsWidgets);
    expect(movedBy<SharedAxisTransition>('上'), findsNothing);
  });

  testWidgets('1段下の画面は、横に滑って現れる', (tester) async {
    await pumpHalfway(tester, below: .topLevel, above: .forwardBackward);

    final transition = tester.widget<SharedAxisTransition>(
      movedBy<SharedAxisTransition>('上').first,
    );
    expect(transition.transitionType, SharedAxisTransitionType.horizontal);
  });

  testWidgets('下の画面は、自分の型でなく上に来た画面の型で退く', (tester) async {
    await pumpHalfway(tester, below: .topLevel, above: .forwardBackward);

    final exits = tester.widgetList<SharedAxisTransition>(
      movedBy<SharedAxisTransition>('下'),
    );
    expect(exits.any((t) => t.secondaryAnimation.value > 0), isTrue);
    final ownExit = tester.widgetList<FadeThroughTransition>(
      movedBy<FadeThroughTransition>('下'),
    );
    expect(ownExit.every((t) => t.secondaryAnimation.value == 0), isTrue);
  });
}
