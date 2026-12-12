import 'package:nocsis/components/problem_notice.dart';
import 'package:nocsis/core/in_app_navigation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/empty_list.dart';
import 'package:nocsis/components/notice_text.dart';
import 'package:nocsis/components/page_body.dart';
import 'package:nocsis/features/console/displays/display_list.dart';
import 'package:nocsis/features/console/displays/display_url.dart';
import 'package:nocsis/providers/current_group_id.dart';
import 'package:nocsis/providers/displays.dart';
import 'package:nocsis/providers/me.dart';
import 'package:nocsis/generated/api_client/api.enums.swagger.dart';
import 'package:nocsis/routes/router.dart';
import 'package:riverpod_annotation/experimental/scope.dart';

@Dependencies([currentGroupId])
class ConsoleDisplaysPage extends ConsumerWidget {
  const ConsoleDisplaysPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groupId = ref.watch(currentGroupIdProvider);
    final displays = ref.watch(displaysProvider(groupId));
    final granted = watchGrantedPermissions(ref, groupId);
    final canRegister = granted.contains(Permission.roleBindingCreate);

    return PageBody(
      title: '教室ディスプレイ',
      description: '教室に予定や天気を出しておく画面です。表示に使う端末のブラウザで、次の URL を開いて登録します。',
      lead: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 16,
          children: [
            const DisplayUrl(),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (canRegister)
                  FilledButton.tonalIcon(
                    onPressed: () => context.go(
                      RegisterDisplayPageRoute(groupId).location,
                      extra: openedInApp,
                    ),
                    icon: const Icon(Symbols.add),
                    label: const Text('ディスプレイを登録'),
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
      ],
      children: [
        PageSection(
          title: '登録済みの端末',
          children: [
            switch (displays) {
              AsyncData(:final value) when value.isEmpty => const EmptyList(
                'まだありません。',
              ),
              AsyncData(:final value) => DisplayList(
                groupId: groupId,
                canRename: granted.contains(Permission.displayUpdate),
                displays: value,
              ),
              AsyncError() => const NoticeText(unexpectedProblemMessage),
              _ => const DisplayListSkeleton(),
            },
          ],
        ),
      ],
    );
  }
}
