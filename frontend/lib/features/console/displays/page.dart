import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/page_body.dart';
import 'package:nocsis/features/console/displays/display_list.dart';
import 'package:nocsis/features/console/displays/url_field.dart';
import 'package:nocsis/providers/current_group_id.dart';
import 'package:nocsis/features/console/displays/displays_provider.dart';
import 'package:nocsis/routes/router.dart';
import 'package:riverpod_annotation/experimental/scope.dart';

@Dependencies([currentGroupId])
class ConsoleDisplaysPage extends ConsumerWidget {
  const ConsoleDisplaysPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groupId = ref.watch(currentGroupIdProvider);
    final displays = ref.watch(displaysProvider(groupId));

    return PageBody(
      title: '教室ディスプレイ',
      description: '教室に予定や天気を出しておく画面です。',
      children: [
        PageSection(
          title: '登録方法',
          children: [
            const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                Text('1. 表示に使う端末のブラウザで、次の URL を開く。'),
                Padding(
                  padding: EdgeInsets.only(left: 16),
                  child: DisplayUrlField(),
                ),
                Text('2. 表示された QR コードをスマートフォンで読み取る。'),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: () =>
                      RegisterDisplayDialogRoute(groupId).push(context),
                  icon: const Icon(Symbols.keyboard),
                  label: const Text('コードで登録'),
                ),
                OutlinedButton.icon(
                  onPressed: () => ClassroomPageRoute(groupId).go(context),
                  icon: const Icon(Symbols.open_in_new),
                  label: const Text('この端末で表示'),
                ),
              ],
            ),
          ],
        ),
        PageSection(
          title: '登録済みの端末',
          children: [
            switch (displays) {
              AsyncData(:final value) when value.isEmpty =>
                const EmptyDisplayList(),
              AsyncData(:final value) => DisplayList(
                groupId: groupId,
                displays: value,
              ),
              AsyncError() => const Text('教室ディスプレイを読み込めませんでした。'),
              _ => const DisplayListSkeleton(),
            },
          ],
        ),
      ],
    );
  }
}
