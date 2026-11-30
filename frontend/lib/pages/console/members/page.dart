import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/page_title.dart';
import 'package:nocsis/components/skeleton.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/current_group_id.dart';
import 'package:nocsis/providers/members.dart';
import 'package:nocsis/routes/router.dart';
import 'package:riverpod_annotation/experimental/scope.dart';

@Dependencies([currentGroupId])
class ConsoleMemberPage extends ConsumerWidget {
  const ConsoleMemberPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groupId = ref.watch(currentGroupIdProvider);
    final members = ref.watch(membersProvider(groupId));
    final selection = ref.watch(memberDeleteSelectionProvider(groupId));

    return Align(
      alignment: Alignment.topLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 800),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 48,
          children: [
            const PageTitle('メンバー'),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 16,
              children: [
                if (selection == null)
                  _Actions(groupId: groupId)
                else
                  _DeleteActions(
                    groupId: groupId,
                    selection: selection,
                    members: members.value ?? const [],
                  ),
                switch (members) {
                  AsyncValue(:final value?) when value.isEmpty =>
                    const _EmptyList(),
                  AsyncValue(:final value?) => _MemberList(
                    groupId: groupId,
                    members: value,
                    selection: selection,
                  ),
                  AsyncError() => const Text('メンバーを読み込めませんでした。'),
                  _ => const _ListSkeleton(),
                },
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Actions extends ConsumerWidget {
  final String groupId;

  const _Actions({required this.groupId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        FilledButton.tonalIcon(
          onPressed: () => AddMemberDialogRoute(groupId).push(context),
          icon: const Icon(Symbols.person_add),
          label: const Text('追加'),
        ),
        OutlinedButton.icon(
          onPressed: () => ImportMembersDialogRoute(groupId).push(context),
          icon: const Icon(Symbols.upload_file),
          label: const Text('まとめて追加'),
        ),
        OutlinedButton.icon(
          onPressed: () =>
              ref.read(memberDeleteSelectionProvider(groupId).notifier).start(),
          icon: const Icon(Symbols.delete),
          label: const Text('削除'),
        ),
      ],
    );
  }
}

class _DeleteActions extends ConsumerWidget {
  final String groupId;
  final Set<String> selection;
  final List<Member> members;

  const _DeleteActions({
    required this.groupId,
    required this.selection,
    required this.members,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final notifier = ref.read(memberDeleteSelectionProvider(groupId).notifier);

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        IconButton(
          onPressed: notifier.cancel,
          tooltip: 'キャンセル',
          icon: const Icon(Symbols.close),
        ),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: colorScheme.error,
            foregroundColor: colorScheme.onError,
          ),
          onPressed: selection.isEmpty
              ? null
              : () => DeleteMembersDialogRoute(groupId).push(context),
          icon: const Icon(Symbols.delete),
          label: Text('${selection.length}人を削除'),
        ),
        OutlinedButton(
          onPressed: () => notifier.selectAll(members.map((m) => m.id)),
          child: const Text('すべて選択'),
        ),
      ],
    );
  }
}

class _EmptyList extends StatelessWidget {
  const _EmptyList();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Card.outlined(
      margin: EdgeInsets.zero,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(24),
        child: Text(
          'まだいません。',
          style: TextStyle(color: colorScheme.onSurfaceVariant),
        ),
      ),
    );
  }
}

class _ListSkeleton extends StatelessWidget {
  const _ListSkeleton();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Card.outlined(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Skeleton(
        child: Column(
          children: [
            for (final (index, width) in [120.0, 100.0, 140.0].indexed) ...[
              if (index > 0)
                Divider(height: 1, color: colorScheme.outlineVariant),
              ListTile(
                leading: const SkeletonBlock(width: 16, height: 16),
                title: Align(
                  alignment: Alignment.centerLeft,
                  child: SkeletonBlock(width: width),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 並べ替えは画面を先に動かし、保存に失敗したら読み込み直して戻す
class _MemberList extends ConsumerStatefulWidget {
  final String groupId;
  final List<Member> members;
  final Set<String>? selection;

  const _MemberList({
    required this.groupId,
    required this.members,
    required this.selection,
  });

  @override
  ConsumerState<_MemberList> createState() => _MemberListState();
}

class _MemberListState extends ConsumerState<_MemberList> {
  late List<Member> _members = widget.members;

  @override
  void didUpdateWidget(_MemberList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.members != oldWidget.members) _members = widget.members;
  }

  Future<void> _reorder(int oldIndex, int newIndex) async {
    final reordered = [..._members];
    final moved = reordered.removeAt(oldIndex);
    reordered.insert(newIndex, moved);
    setState(() => _members = reordered);

    final messenger = ScaffoldMessenger.of(context);
    bool succeeded;
    try {
      final client = await ref.read(apiClientProvider.future);
      final response = await client.apiV1GroupsGroupIdMembersOrderPut(
        groupId: widget.groupId,
        body: MembersOrderJson(ids: reordered.map((m) => m.id).toList()),
      );
      succeeded = response.isSuccessful;
    } catch (_) {
      succeeded = false;
    }
    if (!mounted) return;

    if (!succeeded) {
      messenger.showSnackBar(const SnackBar(content: Text('並べ替えを保存できませんでした。')));
    }
    ref.invalidate(membersProvider(widget.groupId));
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final selection = widget.selection;
    final notifier = ref.read(
      memberDeleteSelectionProvider(widget.groupId).notifier,
    );

    return Card.outlined(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: ReorderableListView(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        buildDefaultDragHandles: false,
        onReorderItem: _reorder,
        children: [
          for (final (index, member) in _members.indexed)
            DecoratedBox(
              key: ValueKey(member.id),
              decoration: BoxDecoration(
                border: index == 0
                    ? null
                    : Border(
                        top: BorderSide(color: colorScheme.outlineVariant),
                      ),
              ),
              child: ListTile(
                leading: Text(
                  '${index + 1}',
                  style: textTheme.bodyLarge?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                title: Text(member.name),
                onTap: selection == null
                    ? null
                    : () => notifier.toggle(member.id),
                trailing: selection == null
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: '名前を変更',
                            onPressed: () => RenameMemberDialogRoute(
                              widget.groupId,
                              member.id,
                            ).push(context),
                            icon: const Icon(Symbols.edit),
                          ),
                          ReorderableDragStartListener(
                            index: index,
                            child: const MouseRegion(
                              cursor: SystemMouseCursors.grab,
                              child: Padding(
                                padding: EdgeInsets.all(8),
                                child: Icon(Symbols.drag_indicator),
                              ),
                            ),
                          ),
                        ],
                      )
                    : Checkbox(
                        value: selection.contains(member.id),
                        onChanged: (_) => notifier.toggle(member.id),
                      ),
              ),
            ),
        ],
      ),
    );
  }
}
