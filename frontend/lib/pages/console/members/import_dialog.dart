import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/core/window_size_class.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/pages/console/members/pick_text_file.dart';
import 'package:nocsis/pages/console/members/roster.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/members.dart';
import 'package:nocsis/routes/dialog_page.dart';

/// 一度に追加できる人数。API の上限と同じ
const _limit = 100;

class ImportMembersDialog extends ConsumerStatefulWidget {
  final String groupId;

  const ImportMembersDialog({super.key, required this.groupId});

  @override
  ConsumerState<ImportMembersDialog> createState() =>
      _ImportMembersDialogState();
}

class _ImportMembersDialogState extends ConsumerState<ImportMembersDialog> {
  final _roster = TextEditingController();

  /// 画面を回して幅が変わっても、入力中の欄を作り直さない
  final _contentKey = GlobalKey();

  List<List<String>> _rows = const [];
  int _column = 0;
  bool _hasHeader = false;
  bool _submitting = false;
  String? _error;

  List<String> get _names =>
      rosterNames(_rows, column: _column, hasHeader: _hasHeader);

  String? get _problem {
    final names = _names;
    if (names.length > _limit) return '一度に追加できるのは$_limit人までです。';
    if (firstInvalidName(names) case final name?) {
      return '「$name」は長すぎます。名前は50文字までです。';
    }
    return null;
  }

  bool get _canSubmit => !_submitting && _names.isNotEmpty && _problem == null;

  @override
  void dispose() {
    _roster.dispose();
    super.dispose();
  }

  void _parse() {
    final rows = parseRoster(_roster.text);
    final layout = guessRosterLayout(rows);
    setState(() {
      _rows = rows;
      _column = layout.column;
      _hasHeader = layout.hasHeader;
      // 送り直す前の失敗より、今の名簿の問題を見せる
      _error = null;
    });
  }

  Future<void> _pickFile() async {
    final text = await pickTextFile(accept: '.csv,.tsv,.txt,text/csv');
    if (text == null || !mounted) return;
    _roster.text = text;
    _parse();
  }

  Future<void> _submit() async {
    setState(() {
      _submitting = true;
      _error = null;
    });

    bool succeeded;
    try {
      final client = await ref.read(apiClientProvider.future);
      final response = await client.apiV1GroupsGroupIdMembersPost(
        groupId: widget.groupId,
        body: MembersCreateJson(names: _names),
      );
      succeeded = response.isSuccessful;
    } catch (_) {
      succeeded = false;
    }
    if (!mounted) return;

    if (succeeded) {
      ref.invalidate(membersProvider(widget.groupId));
      closeDialog(context);
      return;
    }

    setState(() {
      _submitting = false;
      _error = '追加できませんでした。';
    });
  }

  @override
  Widget build(BuildContext context) {
    final submitLabel = Text('${_names.length}人を追加');
    final content = KeyedSubtree(key: _contentKey, child: _content(context));

    // M3 では、狭い幅で入力欄のあるダイアログは全画面にする
    if (context.windowSizeClass < .medium) {
      return Dialog.fullscreen(
        child: Scaffold(
          appBar: AppBar(
            leading: IconButton(
              tooltip: '閉じる',
              onPressed: () => closeDialog(context),
              icon: const Icon(Symbols.close),
            ),
            title: const Text('CSV インポート'),
            actions: [
              TextButton(
                onPressed: _canSubmit ? _submit : null,
                child: submitLabel,
              ),
            ],
            actionsPadding: const EdgeInsets.only(right: 8),
          ),
          body: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            child: content,
          ),
        ),
      );
    }

    return AlertDialog(
      title: const Text('CSV インポート'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(child: content),
      ),
      actions: [
        TextButton(
          onPressed: () => closeDialog(context),
          child: const Text('キャンセル'),
        ),
        TextButton(onPressed: _canSubmit ? _submit : null, child: submitLabel),
      ],
    );
  }

  Widget _content(BuildContext context) {
    final columns = _rows.isEmpty
        ? 0
        : _rows.map((row) => row.length).reduce((a, b) => a > b ? a : b);
    final error = _error ?? _problem;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 16,
      children: [
        OutlinedButton.icon(
          onPressed: _pickFile,
          icon: const Icon(Symbols.upload_file),
          label: const Text('CSV ファイルを選ぶ'),
        ),
        TextField(
          controller: _roster,
          minLines: 4,
          maxLines: 4,
          onChanged: (_) => _parse(),
          decoration: InputDecoration(
            border: const OutlineInputBorder(),
            labelText: '名簿',
            alignLabelWithHint: true,
            errorText: error,
            errorMaxLines: 2,
          ),
        ),
        if (columns > 0)
          Wrap(
            spacing: 16,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (columns > 1)
                DropdownMenu<int>(
                  key: ValueKey((_rows, _hasHeader)),
                  initialSelection: _column,
                  label: const Text('名前の列'),
                  onSelected: (column) {
                    if (column != null) setState(() => _column = column);
                  },
                  dropdownMenuEntries: [
                    for (var column = 0; column < columns; column++)
                      DropdownMenuEntry(
                        value: column,
                        label: _columnLabel(column),
                      ),
                  ],
                ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Checkbox(
                    value: _hasHeader,
                    onChanged: (value) =>
                        setState(() => _hasHeader = value ?? false),
                  ),
                  const Text('1行目は見出し'),
                ],
              ),
            ],
          ),
        if (_names.isNotEmpty) _Preview(groupId: widget.groupId, names: _names),
      ],
    );
  }

  /// 見出しがあればその文字、なければ1行目の値で列を見分ける
  String _columnLabel(int column) {
    final first = _rows.first;
    final value = column < first.length ? first[column] : '';
    if (_hasHeader && value.isNotEmpty) return value;
    return value.isEmpty ? '${column + 1}列目' : '${column + 1}列目 ($value)';
  }
}

class _Preview extends ConsumerWidget {
  final String groupId;
  final List<String> names;

  const _Preview({required this.groupId, required this.names});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;
    final start = (ref.watch(membersProvider(groupId)).value?.length ?? 0) + 1;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        Text('追加する人', style: textTheme.titleSmall),
        Card.outlined(
          margin: EdgeInsets.zero,
          child: Column(
            children: [
              for (final (index, name) in names.indexed)
                ListTile(
                  dense: true,
                  // 詰めた行の名前は小さい字になるので、番号も同じ大きさにそろえる
                  leading: Text(
                    '${start + index}',
                    style: textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  title: Text(name, style: textTheme.bodyMedium),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
