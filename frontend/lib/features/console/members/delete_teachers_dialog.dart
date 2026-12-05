import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/features/console/members/selected_teachers.dart';
import 'package:nocsis/features/console/members/teacher_delete_selection_provider.dart';
import 'package:nocsis/features/console/members/teachers_provider.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/routes/dialog_page.dart';

class DeleteTeachersDialog extends ConsumerStatefulWidget {
  final String groupId;

  const DeleteTeachersDialog({super.key, required this.groupId});

  @override
  ConsumerState<DeleteTeachersDialog> createState() =>
      _DeleteTeachersDialogState();
}

class _DeleteTeachersDialogState extends ConsumerState<DeleteTeachersDialog> {
  bool _submitting = false;
  String? _error;

  /// 開いたときに選んでいた人。消し終えて閉じるまでの間に、選択が空になっても書き換えない
  late final List<Teacher> _targets = selectedTeachers(
    ref.read(teachersProvider(widget.groupId)).value ?? const [],
    ref.read(teacherDeleteSelectionProvider(widget.groupId)) ?? const {},
  );

  Future<void> _submit() async {
    setState(() {
      _submitting = true;
      _error = null;
    });

    bool succeeded;
    try {
      final client = await ref.read(apiClientProvider.future);
      final response = await client.apiV1GroupsGroupIdTeachersDeletePost(
        groupId: widget.groupId,
        body: TeachersDeleteJson(ids: [for (final t in _targets) t.id]),
      );
      succeeded = response.isSuccessful;
    } catch (_) {
      succeeded = false;
    }
    if (!mounted) return;

    if (succeeded) {
      ref
          .read(teacherDeleteSelectionProvider(widget.groupId).notifier)
          .cancel();
      ref.invalidate(teachersProvider(widget.groupId));
      closeDialog(context);
      return;
    }

    // ほかの人が先に消したなど、一覧が古いせいで失敗したのかもしれないので読み直す。
    // 読み直せば、いなくなった人は数えず送らない
    ref.invalidate(teachersProvider(widget.groupId));
    setState(() {
      _submitting = false;
      _error = '削除できませんでした。';
    });
  }

  @override
  void initState() {
    super.initState();
    // URL で直接開いたときは、選んだ人がいない
    if (ref.read(teacherDeleteSelectionProvider(widget.groupId)) == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) closeDialog(context);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final names = [for (final teacher in _targets) teacher.name];
    final colorScheme = Theme.of(context).colorScheme;

    return AlertDialog(
      title: Text('${names.length}人を削除しますか？'),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 16,
          children: [
            Text(names.join('、')),
            if (_error case final error?)
              Text(error, style: TextStyle(color: colorScheme.error)),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => closeDialog(context),
          child: const Text('キャンセル'),
        ),
        TextButton(
          onPressed: _submitting || names.isEmpty ? null : _submit,
          child: const Text('削除'),
        ),
      ],
    );
  }
}
