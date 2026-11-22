import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/members.dart';
import 'package:nocsis/routes/dialog_page.dart';

class DeleteMembersDialog extends ConsumerStatefulWidget {
  final String groupId;

  const DeleteMembersDialog({super.key, required this.groupId});

  @override
  ConsumerState<DeleteMembersDialog> createState() =>
      _DeleteMembersDialogState();
}

class _DeleteMembersDialogState extends ConsumerState<DeleteMembersDialog> {
  bool _submitting = false;
  String? _error;

  Future<void> _submit(Set<String> ids) async {
    setState(() {
      _submitting = true;
      _error = null;
    });

    bool succeeded;
    try {
      final client = await ref.read(apiClientProvider.future);
      final response = await client.apiV1GroupsGroupIdMembersDeletePost(
        groupId: widget.groupId,
        body: MembersDeleteJson(ids: ids.toList()),
      );
      succeeded = response.isSuccessful;
    } catch (_) {
      succeeded = false;
    }
    if (!mounted) return;

    if (succeeded) {
      ref.read(memberDeleteSelectionProvider(widget.groupId).notifier).cancel();
      ref.invalidate(membersProvider(widget.groupId));
      closeDialog(context);
      return;
    }

    setState(() {
      _submitting = false;
      _error = '削除できませんでした。';
    });
  }

  @override
  void initState() {
    super.initState();
    // URL で直接開いたときは、選んだ人がいない
    if (ref.read(memberDeleteSelectionProvider(widget.groupId)) == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) closeDialog(context);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final selection =
        ref.watch(memberDeleteSelectionProvider(widget.groupId)) ?? const {};
    final names = [
      for (final member
          in ref.watch(membersProvider(widget.groupId)).value ?? <Member>[])
        if (selection.contains(member.id)) member.name,
    ];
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
          onPressed: _submitting || names.isEmpty
              ? null
              : () => _submit(selection),
          child: const Text('削除'),
        ),
      ],
    );
  }
}
