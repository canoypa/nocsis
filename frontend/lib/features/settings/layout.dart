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
class SettingsLayout extends ConsumerWidget {
  final Widget child;

  const SettingsLayout({super.key, required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groupId = ref.watch(currentGroupIdProvider);

    final sizeClass = context.windowSizeClass;
    final compact = sizeClass < .medium;
    final colorScheme = Theme.of(context).colorScheme;
    final background = compact
        ? colorScheme.surface
        : colorScheme.surfaceContainer;

    // 設定の中の項目の画面では、戻るは設定の画面に戻る
    final path = GoRouterState.of(context).uri.path;
    final inItem = !path.endsWith('/settings');

    return Scaffold(
      backgroundColor: background,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Symbols.arrow_back),
          tooltip: '戻る',
          onPressed: () {
            if (GoRouter.of(context).canPop()) {
              GoRouter.of(context).pop();
            } else if (inItem) {
              SettingsTopPageRoute(groupId).go(context);
            } else {
              PersonalHomePageRoute(groupId).go(context);
            }
          },
        ),
        title: const Text('設定'),
        actions: const [SelectGroupMenu(), AccountMenu()],
        centerTitle: false,
        backgroundColor: background,
        surfaceTintColor: background,
      ),
      body: compact
          ? PaneScrollView(child: child)
          : Panes(
              children: [
                Expanded(
                  child: Pane(child: PaneScrollView(child: child)),
                ),
              ],
            ),
    );
  }
}
