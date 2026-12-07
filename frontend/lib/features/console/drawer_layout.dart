import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nocsis/components/account_menu.dart';
import 'package:nocsis/components/panes.dart';
import 'package:nocsis/components/select_group_menu.dart';
import 'package:nocsis/providers/current_group_id.dart';
import 'package:nocsis/routes/router.dart';
import 'package:riverpod_annotation/experimental/scope.dart';
import 'package:nocsis/core/window_size_class.dart';

@Dependencies([currentGroupId])
class DrawerLayout extends ConsumerWidget {
  final Widget title;
  final Widget child;
  final int navigationIndex;
  final void Function(int) onDestinationSelected;

  /// [NavigationDrawerDestination] と、グループを分ける区切りを並べる
  final List<Widget> navigationItems;

  /// 項目の下の画面を開いているか。狭い幅では、本文が自分の ← と題を出すので、アプリバーを出さない
  final bool isSubpage;

  const DrawerLayout({
    super.key,
    required this.title,
    required this.child,
    required this.navigationIndex,
    required this.onDestinationSelected,
    required this.navigationItems,
    this.isSubpage = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groupId = ref.watch(currentGroupIdProvider);

    return LayoutBuilder(
      builder: (context, constraints) {
        return switch (WindowSizeClass.fromWidth(constraints.maxWidth)) {
          >= .large => _buildWithPane(
            context,
            groupId,
            navigation: _buildDrawer(context),
          ),
          >= .medium => _buildWithPane(
            context,
            groupId,
            navigation: _buildRail(context),
          ),
          _ => _buildCompact(context, groupId),
        };
      },
    );
  }

  Widget _buildBackButton(
    BuildContext context,
    String groupId, {
    VoidCallback? beforeNavigate,
  }) {
    return IconButton(
      icon: const Icon(Symbols.arrow_back),
      onPressed: () {
        final router = GoRouter.of(context);
        beforeNavigate?.call();
        if (router.canPop()) {
          router.pop();
        } else {
          router.go(PersonalHomePageRoute(groupId).location);
        }
      },
    );
  }

  Widget _buildCompact(BuildContext context, String groupId) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: isSubpage
          ? null
          : AppBar(
              leading: Builder(
                builder: (context) => IconButton(
                  icon: const Icon(Symbols.menu),
                  tooltip: 'メニュー',
                  onPressed: () => Scaffold.of(context).openDrawer(),
                ),
              ),
              actions: const [AccountMenu()],
              title: title,
              centerTitle: false,
              backgroundColor: colorScheme.surface,
              surfaceTintColor: colorScheme.surface,
            ),
      drawer: Builder(
        builder: (context) => NavigationDrawer(
          selectedIndex: navigationIndex,
          onDestinationSelected: (value) {
            Navigator.of(context).pop();
            onDestinationSelected(value);
          },
          header: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Row(
              children: [
                _buildBackButton(
                  context,
                  groupId,
                  // Drawer を閉じないと、Drawer 自身が canPop を true にして戻れない
                  beforeNavigate: () => Navigator.of(context).pop(),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: SelectGroupMenu(
                    isExpanded: true,
                    onSelected: () => Navigator.of(context).pop(),
                  ),
                ),
              ],
            ),
          ),
          children: navigationItems,
        ),
      ),
      body: isSubpage
          ? SafeArea(child: PaneScrollView(child: child))
          : PaneScrollView(child: child),
    );
  }

  Widget _buildRail(BuildContext context) {
    return NavigationRail(
      backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
      selectedIndex: navigationIndex,
      onDestinationSelected: onDestinationSelected,
      labelType: NavigationRailLabelType.all,
      groupAlignment: 0,
      scrollable: true,
      destinations: [
        // NavigationRail は目的地しか受け取らず、区切りを出せない
        for (final item
            in navigationItems.whereType<NavigationDrawerDestination>())
          NavigationRailDestination(
            icon: item.icon,
            selectedIcon: item.selectedIcon,
            label: item.label,
            disabled: !item.enabled,
          ),
      ],
    );
  }

  Widget _buildDrawer(BuildContext context) {
    return NavigationDrawer(
      backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
      selectedIndex: navigationIndex,
      onDestinationSelected: onDestinationSelected,
      children: navigationItems,
    );
  }

  Widget _buildWithPane(
    BuildContext context,
    String groupId, {
    required Widget navigation,
  }) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: colorScheme.surfaceContainer,
      appBar: AppBar(
        leading: _buildBackButton(context, groupId),
        actions: const [SelectGroupMenu(), AccountMenu()],
        title: title,
        centerTitle: false,
        backgroundColor: colorScheme.surfaceContainer,
        surfaceTintColor: colorScheme.surfaceContainer,
      ),
      body: Panes(
        navigation: navigation,
        children: [
          Expanded(
            child: Pane(child: PaneScrollView(child: child)),
          ),
        ],
      ),
    );
  }
}
