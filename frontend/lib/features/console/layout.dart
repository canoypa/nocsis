import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:nocsis/custom_icons.dart';
import 'package:nocsis/providers/current_group_id.dart';
import 'package:nocsis/features/console/drawer_layout.dart';
import 'package:nocsis/routes/router.dart';
import 'package:riverpod_annotation/experimental/scope.dart';

@Dependencies([currentGroupId])
class ConsoleLayout extends ConsumerWidget {
  final Widget child;

  const ConsoleLayout({super.key, required this.child});

  /// ドロワーの並びと同じ順
  static const _destinationPaths = [
    ConsoleTopPageRoute.path,
    ConsoleMemberPageRoute.path,
    ConsoleCalendarPageRoute.path,
    ConsoleDayDutyPageRoute.path,
    ConsoleWeatherPageRoute.path,
    ConsoleSlackPageRoute.path,
    ConsoleDisplaysPageRoute.path,
  ];

  int _getNavigationIndex(BuildContext context) {
    final location = GoRouterState.of(context).fullPath!;
    // ダイアログは画面の子ルートなので、開いている間も元の画面を選んだままにする
    final index = _destinationPaths.indexWhere(
      (path) =>
          path != ConsoleTopPageRoute.path &&
          (location == path || location.startsWith('$path/')),
    );
    return index == -1 ? 0 : index;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groupId = ref.watch(currentGroupIdProvider);

    return DrawerLayout(
      title: const Text('管理コンソール'),
      isSubpage:
          GoRouterState.of(context).fullPath ==
          '${ConsoleDisplaysPageRoute.path}/${RegisterDisplayPageRoute.path}',
      navigationIndex: _getNavigationIndex(context),
      onDestinationSelected: (value) {
        final GoRouteData route = switch (value) {
          1 => ConsoleMemberPageRoute(groupId),
          2 => ConsoleCalendarPageRoute(groupId),
          3 => ConsoleDayDutyPageRoute(groupId),
          4 => ConsoleWeatherPageRoute(groupId),
          5 => ConsoleSlackPageRoute(groupId),
          6 => ConsoleDisplaysPageRoute(groupId),
          _ => ConsoleTopPageRoute(groupId),
        };
        route.go(context);
      },
      navigationItems: const [
        NavigationDrawerDestination(
          icon: Icon(Symbols.workspaces),
          selectedIcon: Icon(Symbols.workspaces, fill: 1),
          label: Text('グループ'),
        ),
        NavigationDrawerDestination(
          icon: Icon(Symbols.group),
          selectedIcon: Icon(Symbols.group, fill: 1),
          label: Text('メンバー'),
        ),
        NavigationDrawerDestination(
          icon: Icon(Symbols.calendar_today),
          selectedIcon: Icon(Symbols.calendar_today, fill: 1),
          label: Text('カレンダー'),
        ),
        NavigationDrawerDestination(
          icon: Icon(Symbols.person_pin),
          selectedIcon: Icon(Symbols.person_pin, fill: 1),
          label: Text('日直'),
        ),
        NavigationDrawerDestination(
          icon: Icon(Symbols.wb_sunny),
          selectedIcon: Icon(Symbols.wb_sunny, fill: 1),
          label: Text('気象データ連携'),
        ),
        NavigationDrawerDestination(
          icon: Icon(CustomIcons.slack_outlined),
          selectedIcon: Icon(CustomIcons.slack),
          label: Text('Slack 連携'),
        ),
        NavigationDrawerDestination(
          icon: Icon(Symbols.tv),
          selectedIcon: Icon(Symbols.tv, fill: 1),
          label: Text('教室ディスプレイ'),
        ),
      ],
      child: child,
    );
  }
}
