import 'package:nocsis/core/unexpected_failure.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/features/console/members/member_form_dialog.dart';
import 'package:nocsis/features/console/members/members_provider.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/current_group_id.dart';
import 'package:riverpod_annotation/experimental/scope.dart';

@Dependencies([currentGroupId])
class AddMemberDialog extends ConsumerWidget {
  const AddMemberDialog({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groupId = ref.watch(currentGroupIdProvider);

    return MemberFormDialog(
      title: '生徒を追加',
      submitLabel: '追加',
      memberId: null,
      savedName: const AsyncData(''),
      saveName: (container, name) async {
        try {
          final client = await container.read(apiClientProvider.future);
          final response = await client.apiV1GroupsGroupIdMembersPost(
            groupId: groupId,
            body: MembersCreateJson(names: [name]),
          );
          final added = succeededOrReport(response)
              ? response.body?.items.firstOrNull
              : null;
          if (added != null) container.invalidate(membersProvider(groupId));
          return added?.id;
        } catch (error, stack) {
          reportUnexpected(error, stack);
          return null;
        }
      },
    );
  }
}
