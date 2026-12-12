import 'package:go_router/go_router.dart';
import 'package:nocsis/core/in_app_navigation.dart';
import 'package:nocsis/routes/router.dart';
import 'package:nocsis/providers/displays.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nocsis/core/dialog.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/core/page_operation.dart';
import 'package:nocsis/components/segmented_list.dart';
import 'package:nocsis/components/skeleton.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/features/console/displays/remove_dialog.dart';

/// 読み込み中の [DisplayList]。端末の数は分からないので 2 行出す
class DisplayListSkeleton extends StatelessWidget {
  const DisplayListSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return Skeleton(
      child: SegmentedList(
        children: [
          for (final width in [140.0, 100.0])
            ListTile(
              leading: const SkeletonBlock(width: 24, height: 24),
              title: Align(
                alignment: Alignment.centerLeft,
                child: SkeletonBlock(width: width),
              ),
            ),
        ],
      ),
    );
  }
}

class DisplayList extends StatelessWidget {
  final String groupId;
  final List<Display> displays;

  /// 名前を変えられない相手には、名前の変更のダイアログの URL は開けないので、ボタンを出さない
  final bool canRename;

  const DisplayList({
    super.key,
    required this.groupId,
    required this.displays,
    required this.canRename,
  });

  @override
  Widget build(BuildContext context) {
    return SegmentedList(
      children: [
        for (final display in displays)
          if (display.removedAt == null)
            _ActiveTile(
              groupId: groupId,
              display: display,
              canRename: canRename,
            )
          else
            _RemovedTile(groupId: groupId, display: display),
      ],
    );
  }
}

class _ActiveTile extends StatelessWidget {
  final String groupId;
  final Display display;
  final bool canRename;

  const _ActiveTile({
    required this.groupId,
    required this.display,
    required this.canRename,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: const Icon(Symbols.tv),
      title: Text(display.name),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (canRename)
            IconButton(
              tooltip: '名前を変更',
              onPressed: () => context.go(
                RenameDisplayDialogRoute(groupId, display.id).location,
                extra: openedInApp,
              ),
              icon: const Icon(Symbols.edit),
            ),
          IconButton(
            tooltip: '登録を解除',
            onPressed: () => showHistoryDialog(
              context,
              builder: (_) => ActiveDisplayBuilder(
                groupId: groupId,
                displayId: display.id,
                builder: (display) =>
                    RemoveDisplayDialog(groupId: groupId, display: display),
              ),
            ),
            icon: const Icon(Symbols.logout),
          ),
        ],
      ),
    );
  }
}

class _RemovedTile extends StatelessWidget {
  final String groupId;
  final Display display;

  const _RemovedTile({required this.groupId, required this.display});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return ListTile(
      leading: Icon(Symbols.tv_off, color: colorScheme.onSurfaceVariant),
      title: Text(
        display.name,
        style: TextStyle(color: colorScheme.onSurfaceVariant),
      ),
      subtitle: const Text('登録が解除されています。使うときは端末で登録し直してください。'),
      trailing: IconButton(
        tooltip: '閉じる',
        onPressed: () async {
          final container = ProviderScope.containerOf(context, listen: false);
          // 読み直すと行が消えるので、失敗を知らせてから読み直す
          await runPageOperation(
            context,
            () => deleteDisplay(container, groupId, display.id),
          );
          container.invalidate(displaysProvider(groupId));
        },
        icon: const Icon(Symbols.close),
      ),
    );
  }
}
