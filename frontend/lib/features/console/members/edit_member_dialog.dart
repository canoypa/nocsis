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
class EditMemberDialog extends ConsumerWidget {
  final String memberId;

  const EditMemberDialog({super.key, required this.memberId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groupId = ref.watch(currentGroupIdProvider);
    final members = ref.watch(membersProvider(groupId));

    return MemberFormDialog(
      title: '生徒を編集',
      submitLabel: '保存',
      memberId: memberId,
      savedName: members.whenData(
        (members) => members.where((m) => m.id == memberId).firstOrNull?.name,
      ),
      saveName: (container, name) async {
        var succeeded = false;
        try {
          final client = await container.read(apiClientProvider.future);
          final response = await client.apiV1GroupsGroupIdMembersMemberIdPatch(
            groupId: groupId,
            memberId: memberId,
            body: MemberPatchJson(name: name),
          );
          succeeded = succeededOrReport(response, expected: {404});
        } catch (error, stack) {
          reportUnexpected(error, stack);
          // 送れたかどうか分からないときも、失敗として送り直せるようにする
        }
        // 失敗したのは、ほかの人が消したなど一覧が古いせいかもしれないので、どちらでも読み直す
        container.invalidate(membersProvider(groupId));
        return succeeded ? memberId : null;
      },
      notFound: '生徒が見つかりませんでした。',
    );
  }
}
