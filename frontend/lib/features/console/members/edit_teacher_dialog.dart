import 'package:nocsis/core/unexpected_failure.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/features/console/members/member_form_dialog.dart';
import 'package:nocsis/features/console/members/teachers_provider.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/current_group_id.dart';
import 'package:riverpod_annotation/experimental/scope.dart';

@Dependencies([currentGroupId])
class EditTeacherDialog extends ConsumerWidget {
  final String teacherId;

  const EditTeacherDialog({super.key, required this.teacherId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groupId = ref.watch(currentGroupIdProvider);
    final teachers = ref.watch(teachersProvider(groupId));

    return MemberFormDialog(
      title: '先生を編集',
      submitLabel: '保存',
      memberId: teacherId,
      savedName: teachers.whenData(
        (teachers) =>
            teachers.where((t) => t.id == teacherId).firstOrNull?.name,
      ),
      saveName: (container, name) async {
        var succeeded = false;
        try {
          final client = await container.read(apiClientProvider.future);
          final response = await client
              .apiV1GroupsGroupIdTeachersTeacherIdPatch(
                groupId: groupId,
                teacherId: teacherId,
                body: TeacherPatchJson(name: name),
              );
          succeeded = succeededOrReport(response, expected: {404});
        } catch (error, stack) {
          reportUnexpected(error, stack);
          // 送れたかどうか分からないときも、失敗として送り直せるようにする
        }
        // 失敗したのは、ほかの人が消したなど一覧が古いせいかもしれないので、どちらでも読み直す
        container.invalidate(teachersProvider(groupId));
        return succeeded ? teacherId : null;
      },
      notFound: '先生が見つかりませんでした。',
    );
  }
}
