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

enum Navigation {
  home(label: "ホーム", icon: Symbols.school),
  events(label: "イベント", icon: Symbols.event);

  final String label;
  final IconData icon;

  const Navigation({required this.label, required this.icon});
}

@Dependencies([currentGroupId])
class MainPage extends ConsumerWidget {
  final Widget child;
  final GoRouterState navigationState;

  const MainPage({
    super.key,
    required this.navigationState,
    required this.child,
  });

  Widget _buildNavRail(
    BuildContext context,
    Navigation navigation,
    String groupId,
  ) {
    return NavigationRail(
      backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
      // top padding, but it doesn't look like it
      leading: const SizedBox(height: 8),
      selectedIndex: navigation.index,
      destinations: Navigation.values
          .map(
            (e) => NavigationRailDestination(
              label: Text(e.label),
              icon: Icon(e.icon),
              selectedIcon: Icon(e.icon, fill: 1),
            ),
          )
          .toList(),
      onDestinationSelected: (value) {
        final nav = Navigation.values[value];

        if (nav == Navigation.home) {
          PersonalHomePageRoute(groupId).go(context);
        } else if (nav == Navigation.events) {
          PersonalEventsPageRoute(groupId).go(context);
        }
      },
      labelType: NavigationRailLabelType.all,
    );
  }

  Widget _buildNavBar(
    BuildContext context,
    Navigation navigation,
    String groupId,
  ) {
    return NavigationBar(
      selectedIndex: navigation.index,
      destinations: Navigation.values
          .map(
            (e) => NavigationDestination(
              label: e.label,
              icon: Icon(e.icon),
              selectedIcon: Icon(e.icon, fill: 1),
            ),
          )
          .toList(),
      onDestinationSelected: (value) {
        final nav = Navigation.values[value];

        if (nav == Navigation.home) {
          PersonalHomePageRoute(groupId).go(context);
        } else if (nav == Navigation.events) {
          PersonalEventsPageRoute(groupId).go(context);
        }
      },
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final nav = switch (navigationState.fullPath) {
      PersonalEventsPageRoute.path => Navigation.events,
      _ => Navigation.home,
    };

    final groupId = ref.watch(currentGroupIdProvider);

    return LayoutBuilder(
      builder: ((context, constraints) {
        final isLargeScreen =
            WindowSizeClass.fromWidth(constraints.minWidth) >= .large;

        final colorScheme = Theme.of(context).colorScheme;
        final compact = context.windowSizeClass < .medium;
        // compact では、中身がアプリバーの下をくぐったときの色の変化を残す
        final background = compact ? null : colorScheme.surfaceContainer;

        return Scaffold(
          backgroundColor: background,
          appBar: AppBar(
            actions: const [SelectGroupMenu(), AccountMenu()],
            backgroundColor: background,
            surfaceTintColor: background,
          ),
          body: compact
              ? child
              : Panes(
                  navigation: isLargeScreen
                      ? _buildNavRail(context, nav, groupId)
                      : null,
                  children: [Expanded(child: Pane(child: child))],
                ),
          bottomNavigationBar: !isLargeScreen
              ? _buildNavBar(context, nav, groupId)
              : null,
        );
      }),
    );
  }
}
