import 'package:animations/animations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nocsis/core/browser_history.dart';
import 'package:nocsis/core/stack_navigation.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/empty_state.dart';
import 'package:nocsis/components/panes.dart';
import 'package:nocsis/core/window_size_class.dart';
import 'package:nocsis/features/licenses/licenses_load_error.dart';
import 'package:nocsis/features/licenses/licenses_provider.dart';
import 'package:nocsis/features/licenses/package_licenses_view.dart';
import 'package:nocsis/features/licenses/package_list.dart';
import 'package:nocsis/features/licenses/package_search_bar.dart';
import 'package:nocsis/routes/router.dart';

/// パッケージの一覧と、選んだパッケージのライセンスの全文。expanded 以上の幅では
/// 2つを並べ、それより狭い幅では1つずつ出す
class LicensesPage extends StatefulWidget {
  final String? package;

  const LicensesPage({super.key, this.package});

  @override
  State<LicensesPage> createState() => _LicensesPageState();
}

class _LicensesPageState extends State<LicensesPage> {
  // 全文から一覧に戻っても絞り込みを残す
  final _query = TextEditingController();

  /// 一覧から全文へ入ったときに、ブラウザの履歴を1つ積んだ。
  /// 並べる幅では選び直すたびに積まないよう、1つずつ出す幅でだけ積む
  bool _packageInHistory = false;

  @override
  void didUpdateWidget(LicensesPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    // ブラウザの戻る・進むで一覧と全文を行き来したときも、積んだ履歴があるかを合わせる
    if (widget.package == null) {
      _packageInHistory = false;
    } else if (oldWidget.package == null) {
      _packageInHistory =
          context.windowSizeClass < .expanded && isStacked(context);
    }
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _leave() => leaveScreen(
    context,
    const TopPageRoute().location,
    addedToHistory: _packageInHistory ? 1 : 0,
  );

  void _select(String package) {
    goWithinStack(
      context,
      LicensesPageRoute(package: package).location,
      addToHistory: context.windowSizeClass < .expanded,
    );
  }

  void _backToList() {
    if (_packageInHistory && backInBrowserHistory()) {
      // 戻った知らせが届く前に続けて押されても、2つ戻らない
      _packageInHistory = false;
      return;
    }
    goWithinStack(context, const LicensesPageRoute().location);
  }

  @override
  Widget build(BuildContext context) {
    final sizeClass = context.windowSizeClass;

    if (sizeClass >= .expanded) {
      return _TwoPaneLayout(
        package: widget.package,
        query: _query,
        sizeClass: sizeClass,
        onBack: _leave,
        onSelected: _select,
      );
    }

    final horizontal = paneMargin(context);
    final bottom = MediaQuery.paddingOf(context).bottom + horizontal;

    return PageTransitionSwitcher(
      reverse: widget.package == null,
      transitionBuilder: (child, animation, secondaryAnimation) {
        return SharedAxisTransition(
          animation: animation,
          secondaryAnimation: secondaryAnimation,
          transitionType: SharedAxisTransitionType.horizontal,
          child: child,
        );
      },
      child: switch (widget.package) {
        null => Scaffold(
          key: const ValueKey(('list',)),
          appBar: AppBar(
            leading: _BackButton(onPressed: _leave),
            title: const Text('ライセンス'),
            centerTitle: false,
            // 一覧は検索ボックスの下で流れ、アプリバーの下をくぐらないので、分けるための色を付けない
            notificationPredicate: (_) => false,
          ),
          body: Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(horizontal, 8, horizontal, 8),
                child: PackageSearchBar(controller: _query),
              ),
              Expanded(
                child: ListenableBuilder(
                  listenable: _query,
                  builder: (context, _) => PackageList(
                    query: _query.text,
                    padding: EdgeInsets.only(bottom: bottom),
                    onSelected: _select,
                  ),
                ),
              ),
            ],
          ),
        ),
        // 一覧と全文は同じルートなので、端末の戻る操作で積まれたページが無くなるのを止めて一覧に戻す
        final package => PopScope(
          key: ValueKey(('package', package)),
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _backToList();
          },
          child: Scaffold(
            appBar: AppBar(leading: _BackButton(onPressed: _backToList)),
            body: PackageLicensesView(
              package: package,
              padding: EdgeInsets.fromLTRB(horizontal, 8, horizontal, bottom),
            ),
          ),
        ),
      },
    );
  }
}

class _TwoPaneLayout extends ConsumerWidget {
  final String? package;
  final TextEditingController query;
  final WindowSizeClass sizeClass;
  final VoidCallback onBack;
  final ValueChanged<String> onSelected;

  const _TwoPaneLayout({
    required this.package,
    required this.query,
    required this.sizeClass,
    required this.onBack,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final loadFailed = ref.watch(
      licensesProvider.select((snapshot) => snapshot.hasError),
    );

    return Scaffold(
      backgroundColor: colorScheme.surfaceContainer,
      appBar: AppBar(
        leading: _BackButton(onPressed: onBack),
        title: const Text('ライセンス'),
        centerTitle: false,
        backgroundColor: colorScheme.surfaceContainer,
        // 中身はペインの中で流れ、アプリバーの下をくぐらないので、分けるための色を付けない
        notificationPredicate: (_) => false,
      ),
      body: Panes(
        children: [
          SizedBox(
            // M3 の list-detail の固定ペインの幅
            width: sizeClass >= .large ? 412 : 360,
            child: Pane(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: PackageSearchBar(controller: query),
                  ),
                  Expanded(
                    child: ListenableBuilder(
                      listenable: query,
                      builder: (context, _) => PackageList(
                        query: query.text,
                        selected: package,
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                        itemShape: const RoundedRectangleBorder(
                          borderRadius: BorderRadius.all(Radius.circular(16)),
                        ),
                        onSelected: onSelected,
                        // 読み込みは一覧と全文で1回なので、失敗も1か所にだけ出す
                        showsLoadError: false,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: Pane(
              // 選び直すと、前のパッケージとつながりのない全文に入れ替わるので、M3 の
              // top level の動き (消えきってから現れる) で入れ替える
              child: PageTransitionSwitcher(
                // 既定の中央寄せだと、短い文や読み込み中の形がペインの中央に寄る
                layoutBuilder: (entries) =>
                    Stack(fit: StackFit.expand, children: entries),
                transitionBuilder: (child, animation, secondaryAnimation) {
                  return FadeThroughTransition(
                    animation: animation,
                    secondaryAnimation: secondaryAnimation,
                    fillColor: colorScheme.surface,
                    child: child,
                  );
                },
                child: switch (package) {
                  null when loadFailed => LicensesLoadError(
                    key: const ValueKey(('error',)),
                    padding: paneContentPadding(context),
                  ),
                  null => const EmptyState(
                    key: ValueKey(('none',)),
                    icon: Symbols.license,
                    text: 'パッケージが選択されていません。',
                  ),
                  final package => PackageLicensesView(
                    key: ValueKey(('package', package)),
                    package: package,
                    padding: paneContentPadding(context),
                  ),
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BackButton extends StatelessWidget {
  final VoidCallback onPressed;

  const _BackButton({required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: const Icon(Symbols.arrow_back),
      tooltip: '戻る',
      onPressed: onPressed,
    );
  }
}
