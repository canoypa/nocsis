import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/page_title.dart';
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

    return Align(
      alignment: Alignment.topLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 800),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 48,
          children: [
            const PageTitle('グループ'),
            if (group case AsyncValue(hasError: true, hasValue: false))
              const Text('グループを読み込めませんでした。')
            else
              // グループを切り替えたら、前のグループの入力を残さない
              _GroupNameForm(key: ValueKey(groupId), group: group.value),
          ],
        ),
      ),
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
  String? _error;

  /// いま保存されているとわかっている名前。保存したら、取り直すのを待たずにその名前にする
  late String? _savedName = widget.group?.name;

  bool get _canSubmit {
    final savedName = _savedName;
    return widget.group != null &&
        savedName != null &&
        !_submitting &&
        _name.text.trim() != savedName &&
        isValidGroupName(_name.text);
  }

  @override
  void didUpdateWidget(_GroupNameForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 取り直した名前が保存の前と同じでも、取り直したもののほうを正とする
    final group = widget.group;
    if (group == null || identical(group, oldWidget.group)) return;

    // 書き換えている途中の名前は上書きしない
    final isEdited = _name.text != (_savedName ?? '');
    if (!isEdited && _name.text != group.name) {
      _name.value = TextEditingValue(
        text: group.name,
        selection: TextSelection.collapsed(offset: group.name.length),
      );
      _error = null;
    }
    _savedName = group.name;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final group = widget.group!;
    final name = _name.text.trim();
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
        body: GroupPatchJson(name: name),
      );
      succeeded = response.isSuccessful;
    } catch (_) {
      succeeded = false;
    }
    if (!mounted) return;

    if (succeeded) {
      _name.text = _name.text.trim();
      _savedName = name;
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
          decoration: InputDecoration(
            border: const OutlineInputBorder(),
            labelText: 'グループ名',
            errorText: _error,
          ),
        ),
        FilledButton(
          onPressed: _canSubmit ? _submit : null,
          child: const Text('保存'),
        ),
      ],
    );
  }
}
