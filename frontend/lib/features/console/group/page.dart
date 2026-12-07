import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/notice_text.dart';
import 'package:nocsis/components/page_body.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/features/console/group/group_name.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/current_group_id.dart';
import 'package:nocsis/features/console/group/group_provider.dart';
import 'package:nocsis/providers/me.dart';
import 'package:riverpod_annotation/experimental/scope.dart';

@Dependencies([currentGroupId])
class ConsoleGroupPage extends ConsumerWidget {
  const ConsoleGroupPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groupId = ref.watch(currentGroupIdProvider);
    final group = ref.watch(groupProvider(groupId));

    return PageBody(
      title: 'グループ',
      children: [
        if (group case AsyncValue(hasError: true, hasValue: false))
          const NoticeText('グループを読み込めませんでした。')
        else
          // グループを切り替えたら、前のグループの入力を残さない
          _GroupNameForm(key: ValueKey(groupId), group: group.value),
      ],
    );
  }
}

class _GroupNameForm extends ConsumerStatefulWidget {
  /// 読み込みが終わるまでは null
  final Group? group;

  const _GroupNameForm({super.key, required this.group});

  @override
  ConsumerState<_GroupNameForm> createState() => _GroupNameFormState();
}

class _GroupNameFormState extends ConsumerState<_GroupNameForm> {
  late final _name = TextEditingController(text: widget.group?.name);
  bool _submitting = false;

  /// 保存した名前。取り直しが届くまでは [_GroupNameForm.group] が前の名前のままなので、これと比べる
  String? _savedName;
  String? _error;

  bool get _canSubmit {
    final group = widget.group;
    return group != null &&
        !_submitting &&
        _name.text.trim() != (_savedName ?? group.name) &&
        isValidGroupName(_name.text);
  }

  @override
  void didUpdateWidget(_GroupNameForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 保存のあとに取り直したときは、入力中の文字を上書きしない
    final group = widget.group;
    if (oldWidget.group == null && group != null) {
      _name.text = group.name;
    }
    if (group?.name != oldWidget.group?.name) {
      _savedName = null;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final group = widget.group!;
    setState(() {
      _submitting = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);

    bool succeeded;
    try {
      final client = await ref.read(apiClientProvider.future);
      final response = await client.apiV1GroupsIdPatch(
        id: group.id,
        body: GroupPatchJson(name: _name.text.trim()),
      );
      succeeded = response.isSuccessful;
    } catch (_) {
      succeeded = false;
    }
    if (!mounted) return;

    if (succeeded) {
      _name.text = _name.text.trim();
      _savedName = _name.text;
      ref.invalidate(groupProvider(group.id));
      // グループの切り替えメニューにも名前が出る
      ref.invalidate(meProvider);
      messenger.showSnackBar(const SnackBar(content: Text('グループ名を保存しました。')));
    }

    setState(() {
      _submitting = false;
      _error = succeeded ? null : 'グループ名を保存できませんでした。';
    });
  }

  @override
  Widget build(BuildContext context) {
    // 文字数の表示が入力欄の下に場所をとるので、ボタンとの間は詰める
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        TextField(
          controller: _name,
          enabled: widget.group != null,
          maxLength: 50,
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _canSubmit ? _submit() : null,
          decoration: InputDecoration(labelText: 'グループ名', errorText: _error),
        ),
        FilledButton(
          onPressed: _canSubmit ? _submit : null,
          child: const Text('保存'),
        ),
      ],
    );
  }
}
