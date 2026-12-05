import 'package:animations/animations.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/core/window_size_class.dart';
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

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _leave() {
    if (context.canPop()) {
      context.pop();
    } else {
      const TopPageRoute().go(context);
    }
  }

  void _select(String package) {
    LicensesPageRoute(package: package).go(context);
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

    final horizontal = sizeClass < .medium ? 16.0 : 24.0;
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
            if (!didPop) const LicensesPageRoute().go(context);
          },
          child: Scaffold(
            appBar: AppBar(
              leading: _BackButton(
                onPressed: () => const LicensesPageRoute().go(context),
              ),
            ),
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

class _TwoPaneLayout extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final contentPadding = sizeClass >= .large ? 64.0 : 24.0;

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
      body: Padding(
        padding: const EdgeInsets.all(8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              // M3 の list-detail の固定ペインの幅
              width: sizeClass >= .large ? 412 : 360,
              child: _Pane(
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
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _Pane(
                // 選び直すと、前のパッケージとつながりのない全文に入れ替わるので、M3 の
                // top level の動き (消えきってから現れる) で入れ替える
                child: PageTransitionSwitcher(
                  transitionBuilder: (child, animation, secondaryAnimation) {
                    return FadeThroughTransition(
                      animation: animation,
                      secondaryAnimation: secondaryAnimation,
                      fillColor: colorScheme.surface,
                      child: child,
                    );
                  },
                  child: switch (package) {
                    null => const _NoPackageSelected(),
                    final package => PackageLicensesView(
                      key: ValueKey(('package', package)),
                      package: package,
                      padding: EdgeInsets.all(contentPadding),
                    ),
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Pane extends StatelessWidget {
  final Widget child;

  const _Pane({required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.hardEdge,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: const BorderRadius.all(Radius.circular(28)),
      ),
      // 一覧の押したときの波紋をペインの上に描く
      child: Material(type: MaterialType.transparency, child: child),
    );
  }
}

class _NoPackageSelected extends StatelessWidget {
  const _NoPackageSelected() : super(key: const ValueKey(('none',)));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;

    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Symbols.license, size: 48, color: color),
          const SizedBox(height: 16),
          Text(
            'パッケージが選択されていません。',
            style: theme.textTheme.bodyLarge?.copyWith(color: color),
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
