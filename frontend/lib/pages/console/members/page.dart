import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/page_title.dart';
import 'package:nocsis/components/skeleton.dart';
import 'package:nocsis/generated/api_client/api.swagger.dart';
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
                FilledButton.tonalIcon(
                  onPressed: () => AddMemberDialogRoute(groupId).push(context),
                  icon: const Icon(Symbols.person_add),
                  label: const Text('追加'),
                ),
                switch (members) {
                  AsyncValue(:final value?) when value.isEmpty =>
                    const _EmptyList(),
                  AsyncValue(:final value?) => _MemberList(members: value),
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

/// 表の1行の並び。見出しの行と生徒の行で列の位置をそろえるため、並べ方はここだけが決める。
/// 文字を、カードの端から 16dp に置く
class _TableRow extends StatelessWidget {
  static const _inset = 16.0;

  final double height;
  final Widget number;
  final Widget name;

  const _TableRow({
    required this.height,
    required this.number,
    required this.name,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: _inset),
      child: Row(
        spacing: 16,
        children: [
          SizedBox(width: 40, child: number),
          Expanded(child: name),
        ],
      ),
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
              _TableRow(
                height: 52,
                number: const Align(
                  alignment: Alignment.centerLeft,
                  child: SkeletonBlock(width: 16, height: 16),
                ),
                name: Align(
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

class _MemberList extends StatelessWidget {
  final List<Member> members;

  const _MemberList({required this.members});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final headingStyle = textTheme.titleSmall?.copyWith(
      color: colorScheme.onSurfaceVariant,
    );

    return Card.outlined(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          ColoredBox(
            color: colorScheme.surfaceContainerLow,
            child: _TableRow(
              height: 48,
              number: Text('番号', style: headingStyle),
              name: Text('名前', style: headingStyle),
            ),
          ),
          for (final member in members)
            DecoratedBox(
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(color: colorScheme.outlineVariant),
                ),
              ),
              child: _TableRow(
                height: 52,
                number: Text(
                  '${member.number}',
                  style: textTheme.bodyLarge?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                name: Text(
                  member.name,
                  style: textTheme.bodyLarge,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
