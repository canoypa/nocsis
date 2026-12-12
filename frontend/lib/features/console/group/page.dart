import 'package:nocsis/core/unexpected_failure.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/notice_text.dart';
import 'package:nocsis/components/page_body.dart';
import 'package:nocsis/components/problem_notice.dart';
import 'package:nocsis/core/page_operation.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/features/console/group/group_name.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/current_group_id.dart';
import 'package:nocsis/providers/group.dart';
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
          const NoticeText(unexpectedProblemMessage)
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

  /// 保存してから、まだ入力を変えていない
  bool _justSaved = false;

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
    if (group != null && !identical(group, oldWidget.group)) {
      _savedName = group.name;
      if (_name.text != _savedName) _justSaved = false;
    }
    // 保存のあとに取り直したときは、入力中の文字を上書きしない
    if (oldWidget.group == null && group != null) {
      _name.text = group.name;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final groupId = widget.group!.id;
    final name = _name.text.trim();
    setState(() => _submitting = true);
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context, listen: false);

    final succeeded = await runPageOperation(
      context,
      () => _saveGroupName(ref, groupId, name),
    );
    container.invalidate(groupProvider(groupId));
    if (succeeded) {
      // グループの切り替えメニューにも名前が出る
      container.invalidate(meProvider);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('グループ名を保存しました。')));
    }
    if (!mounted) return;
    setState(() {
      _submitting = false;
      if (succeeded) {
        _name.text = _name.text.trim();
        _savedName = name;
        // 保存している間に書き換えていたら、その名前はまだ保存していない
        _justSaved = _name.text == name;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 16,
      children: [
        TextField(
          controller: _name,
          enabled: widget.group != null,
          maxLength: 50,
          onChanged: (_) => setState(() => _justSaved = false),
          onSubmitted: (_) => _canSubmit ? _submit() : null,
          decoration: const InputDecoration(labelText: 'グループ名'),
        ),
        FilledButton(
          onPressed: _canSubmit ? _submit : null,
          // 自動で消える SnackBar だけでは見えにくい人にも届くよう、押した所でも知らせる
          child: Text(_justSaved ? '保存しました' : '保存'),
        ),
      ],
    );
  }
}

/// グループ名を保存する。保存できたかを返す
Future<bool> _saveGroupName(WidgetRef ref, String groupId, String name) async {
  try {
    final client = await ref.read(apiClientProvider.future);
    final response = await client.apiV1GroupsIdPatch(
      id: groupId,
      body: GroupPatchJson(name: name),
    );
    return succeededOrReport(response);
  } catch (error, stack) {
    reportUnexpected(error, stack);
    return false;
  }
}
