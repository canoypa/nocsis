import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/core/window_size_class.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/components/file_slot.dart';
import 'package:nocsis/core/member_name.dart';
import 'package:nocsis/core/sheet.dart';
import 'package:nocsis/providers/text_file.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/members.dart';
import 'package:nocsis/routes/dialog_page.dart';

/// 一度に追加できる人数。API の上限と同じ
const _limit = 100;

/// 名前の列の見出し。テンプレートの見出しにも使う
const _nameHeading = '名前';

/// 表の区切り。表計算ソフトから貼り付けた表はタブ区切り。
/// ファイルは拡張子で決め、分からなければ中身から判定させる (null)
String? _delimiterOf(TextFile file, {required bool pasted}) {
  final name = file.name.toLowerCase();
  if (pasted || name.endsWith('.tsv')) return '\t';
  if (name.endsWith('.csv')) return ',';
  return null;
}

/// CSV ファイルから、メンバーをまとめて追加する。
/// 列は1行目の見出しで探し、ほかの列は読まない。見出しはテンプレートで渡す
class ImportMembersDialog extends ConsumerStatefulWidget {
  final String groupId;

  const ImportMembersDialog({super.key, required this.groupId});

  @override
  ConsumerState<ImportMembersDialog> createState() =>
      _ImportMembersDialogState();
}

class _ImportMembersDialogState extends ConsumerState<ImportMembersDialog> {
  /// 読み込んだファイルか、貼り付けた表。まだなら null
  TextFile? _file;

  /// 読み込んだ回数。読み込むたびに、行を新しいファイルの中身に入れ替えるのに使う
  var _loads = 0;

  /// 読み込んだのが、貼り付けた表か
  bool _pasted = false;

  /// 読んだ表
  Sheet? _sheet;

  bool _submitting = false;
  String? _error;

  /// 送ったときに、最初に加わる人の番号。
  /// 加えた後にメンバーを読み直しても、閉じるまで番号を変えない
  int? _submittedStart;

  /// ファイルを画面の上に持ってきている間
  bool _dragging = false;
  late final void Function() _stopDrops;

  @override
  void initState() {
    super.initState();
    // ダイアログのどこに落としても受け取り、ブラウザがファイルを開かないようにする
    _stopDrops = listenTextFileDrops(
      onDragging: (dragging) {
        if (mounted) setState(() => _dragging = dragging);
      },
      onDropped: _load,
    );
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    _stopDrops();
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  Future<void> _pickFile() async {
    final file = await ref.read(textFilePickerProvider)(
      accept: '.csv,.tsv,.txt,text/csv',
    );
    if (file != null) _load(file);
  }

  /// 表計算ソフトからコピーした表を読む。表計算ソフトはタブ区切りでコピーする
  Future<void> _paste() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    if (text == null || text.trim().isEmpty) return;
    _load((name: '貼り付けたデータ', text: text), pasted: true);
  }

  /// パソコンでは、ダイアログのどこにいても Ctrl+V (Mac は ⌘V) で貼り付けられる。
  /// ダイアログに文字の入力欄はないので、どこに焦点があっても受け取る
  bool _onKey(KeyEvent event) {
    final keyboard = HardwareKeyboard.instance;
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.keyV ||
        !(keyboard.isControlPressed || keyboard.isMetaPressed)) {
      return false;
    }
    _paste();
    return true;
  }

  void _load(TextFile file, {bool pasted = false}) {
    // 送っている間に入れ替えると、送った表と見せている表が食い違う
    if (!mounted || _submitting) return;
    final sheet = parseSheet(
      file.text,
      delimiter: _delimiterOf(file, pasted: pasted),
    );
    setState(() {
      _loads++;
      _file = file;
      _pasted = pasted;
      _sheet = sheet;
      // 送り直す前の失敗より、今の表の問題を見せる
      _error = null;
    });
  }

  /// 渡す CSV の形を、見出しだけのファイルで渡す
  void _downloadTemplate() {
    ref.read(textFileSaverProvider)((
      name: 'メンバー.csv',
      text: '$_nameHeading\r\n',
    ));
  }

  Future<void> _submit(List<String> names, {required int start}) async {
    setState(() {
      _submitting = true;
      _submittedStart = start;
      _error = null;
    });
    // 送っている間にダイアログを閉じても読み直せるよう、ref でなく container を使う
    final container = ProviderScope.containerOf(context, listen: false);

    var succeeded = false;
    try {
      final client = await container.read(apiClientProvider.future);
      final response = await client.apiV1GroupsGroupIdMembersPost(
        groupId: widget.groupId,
        body: MembersCreateJson(names: names),
      );
      succeeded = response.isSuccessful;
    } catch (_) {
      // 送れたかどうか分からないときも、失敗として送り直せるようにする
    }
    if (succeeded) {
      container.invalidate(membersProvider(widget.groupId));
    }
    if (!mounted) return;

    if (succeeded) {
      closeDialog(context);
      return;
    }

    setState(() {
      _submitting = false;
      _submittedStart = null;
      _error = '追加できませんでした。';
    });
  }

  @override
  Widget build(BuildContext context) {
    // 番号は今のメンバーの続きなので、メンバーを読めるまでは送らない
    final members = ref.watch(membersProvider(widget.groupId)).value;
    final start = _submittedStart ?? (members?.length ?? 0) + 1;
    final sheet = _sheet;
    final hasNameColumn = sheet?.headings.contains(_nameHeading) ?? false;

    // 名前の列が空の行は、表の区切りや空いた番号なので飛ばす
    final rows = [
      if (sheet != null && hasNameColumn)
        for (final row in sheet.rows)
          if (row.values[_nameHeading]!.isNotEmpty) row,
    ];
    final names = [for (final row in rows) row.values[_nameHeading]!];
    final rowProblems = [
      for (final name in names) [if (!isValidMemberName(name)) '名前は50文字までです。'],
    ];

    // 表そのものの問題。これがあれば追加できない
    final String? sheetProblem;
    if (_file == null) {
      sheetProblem = null;
    } else if (sheet == null || sheet.headings.isEmpty) {
      sheetProblem = 'ファイルが空です。';
    } else if (!hasNameColumn) {
      sheetProblem = '「$_nameHeading」の列がありません。';
    } else if (names.isEmpty) {
      // テンプレートを埋めずに渡したときなど
      sheetProblem = '「$_nameHeading」が入った行がありません。';
    } else if (names.length > _limit) {
      sheetProblem = '一度に追加できるのは$_limit人までです。';
    } else {
      sheetProblem = null;
    }
    // 送れなかったことは出すが、同じ表で送り直せる
    final problem = sheetProblem ?? _error;

    final canSubmit =
        !_submitting &&
        members != null &&
        names.isNotEmpty &&
        sheetProblem == null &&
        rowProblems.every((problems) => problems.isEmpty);
    final submit = canSubmit ? () => _submit(names, start: start) : null;

    // 上にファイルの枠を留め、その下で読んだ行だけを流す。
    // ファイルを持ってきている間も行は残し、枠だけで落とせると示す
    final header = _header(
      context,
      problem,
      showTemplate: _file == null || names.isEmpty,
    );
    // 読み込むたびに、行を新しいファイルの中身に入れ替える
    final body = names.isNotEmpty && names.length <= _limit
        ? _Rows(
            key: ValueKey(_loads),
            start: start,
            rows: rows,
            names: names,
            problems: rowProblems,
          )
        : null;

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
            title: const Text('CSV で一括追加'),
            actions: [TextButton(onPressed: submit, child: const Text('追加'))],
            actionsPadding: const EdgeInsets.only(right: 8),
          ),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: header,
              ),
              Expanded(
                child: body == null
                    ? const SizedBox.shrink()
                    : SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(16, 24, 16, 24),
                        child: body,
                      ),
              ),
            ],
          ),
        ),
      );
    }

    return AlertDialog(
      title: const Text('CSV で一括追加'),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            if (body != null)
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(top: 24),
                  child: body,
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => closeDialog(context),
          child: const Text('キャンセル'),
        ),
        TextButton(onPressed: submit, child: const Text('追加')),
      ],
    );
  }

  /// 読み込む CSV ファイルの枠と、ファイル全体の問題。
  /// 渡す前と、見出しが合わず1人も読めないときは、枠に入れるファイルを作れるようテンプレートも出す
  Widget _header(
    BuildContext context,
    String? problem, {
    required bool showTemplate,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final drop = Text(
      'ここにドロップ',
      style: textTheme.titleMedium?.copyWith(color: colorScheme.primary),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 枠はファイルの入る場所で、ファイルが入っても同じ1つの枠。中身だけを入れ替える
        FileSlot(
          filled: _file != null,
          dragging: _dragging,
          child: _file == null
              // 押すのは中のボタン。落とせるかは前もって分からないので、落とせると書かない。
              // ファイルを持ってきたときに、ここに落とせると示す
              ? Padding(
                  key: const ValueKey('empty'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 32,
                  ),
                  child: Column(
                    spacing: 8,
                    children: [
                      Icon(
                        Symbols.upload_file,
                        size: 32,
                        color: colorScheme.primary,
                      ),
                      _OneOf(
                        second: _dragging,
                        first: FilledButton(
                          onPressed: _pickFile,
                          child: const Text('CSV ファイルを選択'),
                        ),
                        secondChild: drop,
                      ),
                    ],
                  ),
                )
              // 渡したのが意図したファイルかを確かめ、違えば選び直す。
              // 行の形は、下の区画と同じものを使う
              : _OneOf(
                  key: const ValueKey('filled'),
                  second: _dragging,
                  first: _ListItem(
                    leading: Icon(
                      _pasted ? Symbols.content_paste : Symbols.description,
                    ),
                    title: _file?.name ?? '',
                    // すぐ選び直す。選ばずに閉じたら、今のファイルのまま
                    trailing: TextButton(
                      onPressed: _pickFile,
                      child: const Text('変更'),
                    ),
                  ),
                  secondChild: drop,
                ),
        ),
        if (problem != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              problem,
              style: textTheme.bodyMedium?.copyWith(color: colorScheme.error),
            ),
          ),
        if (showTemplate)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: _downloadTemplate,
                icon: const Icon(Symbols.download),
                label: const Text('テンプレートをダウンロード'),
              ),
            ),
          ),
      ],
    );
  }
}

/// 同じ場所に重ねた2つの中身の、片方だけを見せる。
/// 大きいほうに合わせて場所をとるので、切り替えても周りが動かない
class _OneOf extends StatelessWidget {
  final bool second;
  final Widget first;
  final Widget secondChild;

  const _OneOf({
    super.key,
    required this.second,
    required this.first,
    required this.secondChild,
  });

  @override
  Widget build(BuildContext context) {
    Widget layer(bool visible, Widget child) => Visibility(
      visible: visible,
      maintainSize: true,
      maintainAnimation: true,
      maintainState: true,
      child: child,
    );

    return Stack(
      alignment: Alignment.center,
      children: [layer(!second, first), layer(second, secondChild)],
    );
  }
}

/// 読んだ CSV の行。エラーがあれば先に挙げ、その後に追加する人を並べる。
/// エラーと追加する人の区切りが分かるよう、区画ごとに枠で囲む
class _Rows extends StatelessWidget {
  /// 最初の行の人に付く番号
  final int start;
  final List<SheetRow> rows;
  final List<String> names;

  /// 行ごとの、使えない値の理由
  final List<List<String>> problems;

  const _Rows({
    super.key,
    required this.start,
    required this.rows,
    required this.names,
    required this.problems,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;
    final fixes = [
      for (final (index, reasons) in problems.indexed)
        if (reasons.isNotEmpty) index,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 24,
      children: [
        // 直すのは CSV なので、CSV の何行目かを添える
        if (fixes.isNotEmpty)
          _Section(
            title: Text(
              'エラー（${fixes.length}件）',
              style: textTheme.titleSmall?.copyWith(color: colorScheme.error),
            ),
            children: [
              for (final index in fixes)
                _ListItem(
                  // 名前の左端を、ファイルや追加する人の行とそろえる
                  leading: Icon(Symbols.error, color: colorScheme.error),
                  title: names[index],
                  details: [
                    Text('行 ${rows[index].line}'),
                    for (final problem in problems[index])
                      Text(problem, style: TextStyle(color: colorScheme.error)),
                  ],
                ),
            ],
          ),
        _Section(
          title: Text(
            '追加するメンバー（${names.length}人）',
            style: textTheme.titleSmall,
          ),
          children: [
            for (final (index, name) in names.indexed)
              _ListItem(leading: Text('${start + index}'), title: name),
          ],
        ),
      ],
    );
  }
}

/// 見出しと、枠で囲んだ行の並び
class _Section extends StatelessWidget {
  final Widget title;
  final List<Widget> children;

  const _Section({required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        title,
        Card.outlined(
          margin: EdgeInsets.zero,
          child: Column(children: children),
        ),
      ],
    );
  }
}

/// 枠の中の1行。M3 のリストの行と同じ形にし、選んだファイルにも CSV の行にも使う。
/// 前に印 (アイコンや番号)、真ん中に見出しとその下の補足、後ろに操作を置く
class _ListItem extends StatelessWidget {
  final Widget? leading;
  final String title;
  final List<Widget> details;
  final Widget? trailing;

  const _ListItem({
    this.leading,
    required this.title,
    this.details = const [],
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;
    final oneLine = details.isEmpty;

    // 1行なら高さ 56 で上下の中央に、補足があれば上下 12 の余白で上にそろえる
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: EdgeInsetsDirectional.fromSTEB(
          16,
          oneLine ? 8 : 12,
          trailing == null ? 16 : 8,
          oneLine ? 8 : 12,
        ),
        child: Row(
          crossAxisAlignment: oneLine
              ? CrossAxisAlignment.center
              : CrossAxisAlignment.start,
          spacing: 16,
          children: [
            if (leading case final leading?)
              IconTheme.merge(
                data: IconThemeData(color: colorScheme.onSurfaceVariant),
                child: DefaultTextStyle.merge(
                  style: textTheme.bodyLarge?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                    // 数字の幅をそろえ、桁が同じなら同じ位置に来るようにする
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                  // 印は幅をそろえた欄の中央に置く。アイコンと番号、桁の違う番号でも、中心の線がそろう
                  child: SizedBox(
                    width: 32,
                    child: Align(
                      alignment: AlignmentDirectional.topCenter,
                      heightFactor: 1,
                      child: leading,
                    ),
                  ),
                ),
              ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: textTheme.bodyLarge,
                    overflow: oneLine ? TextOverflow.ellipsis : null,
                  ),
                  DefaultTextStyle.merge(
                    style: textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 4,
                      children: details,
                    ),
                  ),
                ],
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}
