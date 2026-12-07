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

    // 項目の下の画面は、本文に自分の戻る (一覧へ) を持つ。スマホでは設定のアプリバーを出さず、
    // 画面の上に戻るが2つ並ばないようにする
    final path = GoRouterState.of(context).uri.path;
    final inItem = !path.endsWith('/settings');

    return Scaffold(
      backgroundColor: background,
      appBar: compact && inItem
          ? null
          : AppBar(
              leading: IconButton(
                icon: const Icon(Symbols.arrow_back),
                tooltip: '戻る',
                onPressed: () {
                  // 項目の下の画面からは、設定の画面を飛ばして設定を出る
                  if (!inItem && GoRouter.of(context).canPop()) {
                    GoRouter.of(context).pop();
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
          ? SafeArea(child: PaneScrollView(child: child))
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
