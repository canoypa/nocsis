import 'dart:async';

import 'package:nocsis/core/unexpected_failure.dart';
import 'package:nocsis/components/problem_notice.dart';
import 'package:nocsis/components/notice_text.dart';
import 'package:animations/animations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/generated/api_client/api.swagger.dart';
import 'package:nocsis/features/console/members/file_slot.dart';
import 'package:nocsis/features/console/members/slack_account_cell.dart';
import 'package:nocsis/features/console/members/slack_link.dart';
import 'package:nocsis/features/console/members/slack_provider.dart';
import 'package:nocsis/features/console/members/teachers_provider.dart';
import 'package:nocsis/features/console/members/member_name.dart';
import 'package:nocsis/features/console/members/sheet.dart';
import 'package:nocsis/features/console/members/text_file_provider.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/features/console/members/members_provider.dart';
import 'package:nocsis/features/console/members/slack_member_label.dart';
import 'package:nocsis/components/page_body.dart';
import 'package:nocsis/components/subpage_scaffold.dart';
import 'package:nocsis/core/in_app_navigation.dart';
import 'package:nocsis/core/pending_operations_exit.dart';
import 'package:nocsis/providers/current_group_id.dart';
import 'package:nocsis/providers/pending_operations.dart';
import 'package:nocsis/routes/router.dart';
import 'package:riverpod_annotation/experimental/scope.dart';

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

/// CSV の Slack アカウントの列。ワークスペースの人と、行ごとに確かめた値
typedef _SlackColumn = ({SlackMembers slackMembers, List<SlackImport> imports});

/// CSV ファイルから、メンバーをまとめて追加する。
/// 列は1行目の見出しで探し、ほかの列は読まない。見出しはテンプレートで渡す
@Dependencies([currentGroupId])
class ImportMembersPage extends ConsumerStatefulWidget {
  const ImportMembersPage({super.key});

  @override
  ConsumerState<ImportMembersPage> createState() => _ImportMembersPageState();
}

class _ImportMembersPageState extends ConsumerState<ImportMembersPage> {
  /// 読み込んだファイルか、貼り付けた表。まだなら null
  TextFile? _file;

  /// 読み込んだ回数。読み込むたびに、行を新しいファイルの中身に入れ替えるのに使う
  var _loads = 0;

  /// 読み込んだのが、貼り付けた表か
  bool _pasted = false;

  /// 読んだ表
  Sheet? _sheet;

  bool _submitting = false;

  /// 送ったときの、最初に加わる人の番号と Slack アカウントの列。
  /// 加えた後にメンバーや Slack アカウントを読み直しても、離れるまで番号もエラーも変えない
  ({int start, _SlackColumn? slack})? _submitted;

  /// ファイルを画面の上に持ってきている間
  bool _dragging = false;
  late final void Function() _stopDrops;

  @override
  void initState() {
    super.initState();
    // 画面のどこに落としても受け取り、ブラウザがファイルを開かないようにする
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

  /// パソコンでは、画面のどこにいても Ctrl+V (Mac は ⌘V) で貼り付けられる。
  /// 画面に文字の入力欄はないので、どこに焦点があっても受け取る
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
    // 送り直す前の失敗より、今の表の問題を見せる
    PageBody.clearProblem(context);
    setState(() {
      _loads++;
      _file = file;
      _pasted = pasted;
      _sheet = sheet;
    });
  }

  /// 渡す CSV の形を、見出しだけのファイルで渡す。Slack と連携していれば、その列も入れる
  void _downloadTemplate({required bool withSlack}) {
    final headings = [_nameHeading, if (withSlack) slackAccountLabel];
    ref.read(textFileSaverProvider)((
      name: 'メンバー.csv',
      text: '${headings.join(',')}\r\n',
    ));
  }

  Future<void> _back(String groupId) async {
    // 送っている途中なら結果を待ち、失敗していたら、失敗を見せるために留まる
    if (!await settleBeforeExit(context) || !mounted) return;
    leaveToParent(
      context,
      goParent: () => ConsoleMemberPageRoute(groupId).go(context),
    );
  }

  Future<void> _submit(
    String groupId,
    List<String> names,
    _SlackColumn? slack, {
    required int start,
  }) async {
    PageBody.clearProblem(context);
    setState(() {
      _submitting = true;
      _submitted = (start: start, slack: slack);
    });
    final container = ProviderScope.containerOf(context, listen: false);

    final operations = container.read(pendingOperationsProvider);
    final exitRequests = operations.exitRequests;
    final succeeded = await operations.run(() async {
      final Api client;
      List<Member>? added;
      try {
        client = await container.read(apiClientProvider.future);
        final response = await client.apiV1GroupsGroupIdMembersPost(
          groupId: groupId,
          body: MembersCreateJson(names: names),
        );
        if (!succeededOrReport(response)) return false;
        // 加えた生徒は、送った順に返る
        final items = response.body?.items;
        if (items != null && items.length == names.length) added = items;
      } catch (error, stack) {
        reportUnexpected(error, stack);
        // 送れたかどうか分からないときも、失敗として送り直せるようにする
        return false;
      }
      container.invalidate(membersProvider(groupId));
      // 生徒は加わったので、結びつけを保存できなくても閉じる。表や編集で、設定していないと分かる。
      // ここで失敗にすると、送り直して同じ生徒を2回加えてしまう
      if (added != null && slack != null) {
        for (final (index, value) in slack.imports.indexed) {
          if (value.slackUserId case final slackUserId?) {
            await saveSlackLink(
              client,
              groupId: groupId,
              memberId: added[index].id,
              slackUserId: slackUserId,
            );
          }
        }
        container.invalidate(slackLinksProvider(groupId));
      }
      return true;
    });
    if (!mounted) return;

    if (succeeded) {
      // 送っている間に ← やブラウザの戻るを押していたら、結果を待っていたそちらが戻る。
      // ここでも戻ると、履歴を2つ戻る
      if (operations.exitRequests == exitRequests) unawaited(_back(groupId));
      return;
    }
    setState(() {
      _submitting = false;
      _submitted = null;
    });
    PageBody.showProblem(context);
  }

  @override
  Widget build(BuildContext context) {
    final groupId = ref.watch(currentGroupIdProvider);
    final submitted = _submitted;
    // 番号は今のメンバーの続きなので、メンバーを読めるまでは送らない
    final members = ref.watch(membersProvider(groupId)).value;
    final start = submitted?.start ?? (members?.length ?? 0) + 1;
    final slackMembers = ref.watch(connectedSlackMembersProvider(groupId));
    final slackLinks = ref.watch(slackLinksProvider(groupId));
    final teachers = ref.watch(teachersProvider(groupId)).value;
    // 設定済みの人と見比べられるまでは、Slack アカウントの列を読まない
    final slackReady =
        slackMembers != null &&
        members != null &&
        teachers != null &&
        slackLinks.hasValue;
    final sheet = _sheet;
    final hasNameColumn = sheet?.headings.contains(_nameHeading) ?? false;

    // 名前の列が空の行は、表の区切りや空いた番号なので飛ばす
    final rows = [
      if (sheet != null && hasNameColumn)
        for (final row in sheet.rows)
          if (row.values[_nameHeading]!.isNotEmpty) row,
    ];
    final names = [for (final row in rows) row.values[_nameHeading]!];
    final _SlackColumn? slack = submitted != null
        ? submitted.slack
        : slackReady &&
              sheet != null &&
              sheet.headings.contains(slackAccountLabel)
        ? (
            slackMembers: slackMembers,
            imports: checkSlackImports(
              [for (final row in rows) row.values[slackAccountLabel]!],
              slackMembers,
              slackLinkOwners(
                memberNames(members, teachers),
                slackLinks.requireValue,
              ),
            ),
          )
        : null;
    final rowProblems = [
      for (final (index, name) in names.indexed)
        [
          if (!isValidMemberName(name)) '名前は50文字までです。',
          if (slack?.imports[index].problem case final problem?)
            '$slackAccountLabel$problem',
        ],
    ];

    // Slack アカウントの列があるのに見比べられないまま送ると、列を黙って捨てることになる
    final slackPending =
        submitted == null &&
        slackMembers != null &&
        (sheet?.headings.contains(slackAccountLabel) ?? false) &&
        !slackReady;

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
    final problem = sheetProblem;

    final canSubmit =
        !_submitting &&
        members != null &&
        !slackPending &&
        names.isNotEmpty &&
        sheetProblem == null &&
        rowProblems.every((problems) => problems.isEmpty);
    final submit = canSubmit
        ? () => _submit(groupId, names, slack, start: start)
        : null;

    // ファイルを持ってきている間も行は残し、枠だけで落とせると示す
    final header = _header(
      context,
      problem,
      withSlack: slackReady,
      showTemplate: _file == null || names.isEmpty,
    );
    // 読み込むたびに、行を新しいファイルの中身に入れ替える
    final Widget? body = names.isEmpty || names.length > _limit
        ? null
        : slackPending && slackLinks.hasError
        ? NoticeText(unexpectedProblemMessage, key: ValueKey(_loads))
        : _Rows(
            key: ValueKey(_loads),
            start: start,
            rows: rows,
            names: names,
            slack: slack,
            problems: rowProblems,
          );

    return SubpageScaffold(
      onBack: () => _back(groupId),
      child: PageBody(
        title: 'CSV で一括追加',
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 24,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  header,
                  // 読んだ行の場所は、中身の高さに沿って開く。
                  // 開いたまま別のファイルに入れ替えたときの高さの差は、_Resize が移す
                  _Expand(
                    open: body != null,
                    child: _Resize(
                      child: _swapAfterResize(
                        body == null
                            ? null
                            : Padding(
                                key: body.key,
                                padding: const EdgeInsets.only(top: 24),
                                child: body,
                              ),
                      ),
                    ),
                  ),
                ],
              ),
              // 読んだ行を確かめてから押すので、行の後に置く
              FilledButton(onPressed: submit, child: const Text('追加')),
            ],
          ),
        ],
      ),
    );
  }

  Widget _swap(Widget? child) => _Swap(child: child);

  /// 読んだ行は、上の枠などの高さが変わってから現れる。現れた後に動かないよう、収まるのを待つ
  Widget _swapAfterResize(Widget? child) =>
      _Swap(afterResize: true, child: child);

  /// 読み込む CSV ファイルの枠と、ファイル全体の問題。
  /// 渡す前と、見出しが合わず1人も読めないときは、枠に入れるファイルを作れるようテンプレートも出す
  Widget _header(
    BuildContext context,
    String? problem, {
    required bool withSlack,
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
        // 枠はファイルの入る場所で、ファイルが入っても同じ1つの枠。
        // 中身だけを入れ替え、高さの違いは枠を伸び縮みさせて移す
        FileSlot(
          filled: _file != null,
          dragging: _dragging,
          child: _Resize(
            child: _swap(
              _file == null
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
          ),
        ),
        _Reveal(
          child: problem == null
              ? null
              : Text(
                  problem,
                  style: textTheme.bodyMedium?.copyWith(
                    color: colorScheme.error,
                  ),
                ),
        ),
        _Reveal(
          child: showTemplate
              ? Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    onPressed: () => _downloadTemplate(withSlack: withSlack),
                    icon: const Icon(Symbols.download),
                    label: const Text('テンプレートをダウンロード'),
                  ),
                )
              : null,
        ),
      ],
    );
  }
}

/// 中身の入れ替え。M3 の Clean fades のとおり、今の中身が薄れて消えきってから次の中身が現れる。
/// 消えていく中身は場所をとらずに重ね、大きさは新しい中身に合わせてすぐ変わり始める
class _Swap extends StatelessWidget {
  final Widget? child;

  /// 次の中身を、まわりの大きさの変化 (_Resize) が収まってから出すか。
  /// 読んだ内容は、M3 のとおりレイアウトが落ち着いてから現れ、現れた後に動かないようにする
  /// ("Content should not pop in and shift locations")。
  /// 出さなければ、今の中身が消えたらすぐに出す
  final bool afterResize;

  const _Swap({this.afterResize = false, required this.child});

  /// 消えるのにかける時間。M3 の exit のとおり短くする
  static const _exit = Durations.short2;

  /// 現れるのにかける時間
  static const _enter = Durations.short3;

  /// 次の中身が現れ始めるまでの時間
  Duration get _wait => afterResize ? _Resize.duration : _exit;

  @override
  Widget build(BuildContext context) => PageTransitionSwitcher(
    duration: _wait + _enter,
    // 受け取った幅のまま中身に渡す。Stack の既定では中身が自分の幅まで縮む
    layoutBuilder: (children) => Stack(
      alignment: AlignmentDirectional.topStart,
      fit: StackFit.passthrough,
      // 消えていく中身が新しい中身より大きくても、はみ出して周りに重ならないよう切る
      children: [
        for (final (index, child) in children.indexed)
          index == children.length - 1
              ? child
              : PositionedDirectional(top: 0, start: 0, end: 0, child: child),
      ],
    ),
    // 今の中身がすぐ薄れて消え、続いて次の中身が現れる。
    // M3 は拡大縮小を避けるので、薄れるだけにする。何も無かったところに出すときも同じ間で現れる
    transitionBuilder: (child, primary, secondary) {
      final total = (_wait + _enter).inMicroseconds;
      double at(Duration time) => time.inMicroseconds / total;
      return FadeTransition(
        opacity: secondary.drive(
          Tween<double>(begin: 1, end: 0).chain(
            CurveTween(curve: Interval(0, at(_exit), curve: Easing.standard)),
          ),
        ),
        child: FadeTransition(
          opacity: primary.drive(
            CurveTween(curve: Interval(at(_wait), 1, curve: Easing.standard)),
          ),
          child: child,
        ),
      );
    },
    child: child ?? const SizedBox.shrink(key: ValueKey('none')),
  );
}

/// 大きさの変化を、なめらかに移す
class _Resize extends StatelessWidget {
  final Widget child;

  const _Resize({required this.child});

  /// 画面の中で始まり画面の中で終わる transition なので、M3 の Emphasized と、その組の 500ms で動かす
  static const duration = Durations.long2;
  static const curve = Curves.easeInOutCubicEmphasized;

  @override
  Widget build(BuildContext context) => AnimatedSize(
    duration: duration,
    curve: curve,
    alignment: AlignmentDirectional.topStart,
    child: child,
  );
}

/// 中身の場所を開いたり閉じたりする。中身の高さに割合 (0〜1) を掛けて場所をとり、はみ出す分は切る。
/// 割合を掛けるだけなので、中身が自分で伸び縮みしていても、その途中の高さに沿って開く
/// (ExpansionTile が中身を開くのと同じ作り)。時間と曲線は _Resize と同じ
class _Expand extends StatelessWidget {
  final bool open;
  final Widget child;

  const _Expand({required this.open, required this.child});

  @override
  Widget build(BuildContext context) => ClipRect(
    child: TweenAnimationBuilder<double>(
      tween: Tween(end: open ? 1 : 0),
      duration: _Resize.duration,
      curve: _Resize.curve,
      builder: (context, factor, child) => Align(
        alignment: AlignmentDirectional.topStart,
        heightFactor: factor,
        child: child,
      ),
      child: child,
    ),
  );
}

/// 出したり消したりする1行。消えるときは薄れながら詰め、出るときは場所を広げながら現れる。
/// 消える行に場所を残すと、下の中身が現れた後で動くので、消える行は場所をとらずに重ねる
class _Reveal extends StatelessWidget {
  final Widget? child;

  const _Reveal({required this.child});

  @override
  Widget build(BuildContext context) => _Resize(
    child: AnimatedSwitcher(
      duration: Durations.short4,
      // 消える行は場所をとらずに重なるので、M3 の exit のとおり入るより短く消す
      reverseDuration: Durations.short2,
      switchInCurve: Easing.standard,
      switchOutCurve: Easing.standard,
      layoutBuilder: (current, previous) => Stack(
        alignment: AlignmentDirectional.topStart,
        clipBehavior: Clip.none,
        children: [
          for (final child in previous)
            PositionedDirectional(top: 0, start: 0, end: 0, child: child),
          ?current,
        ],
      ),
      child: switch (child) {
        final child? => Padding(
          key: const ValueKey('shown'),
          padding: const EdgeInsets.only(top: 8),
          child: child,
        ),
        null => const SizedBox(key: ValueKey('hidden'), width: double.infinity),
      },
    ),
  );
}

/// 同じ場所に重ねた2つの中身の、片方だけを見せる。
/// 大きいほうに合わせて場所をとるので、切り替えても周りが動かない。
/// 重なって読めなくならないよう、中身の入れ替え (_Swap) と同じく、今の中身が消えてから次の中身が現れる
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
    final exitEnds =
        _Swap._exit.inMicroseconds /
        (_Swap._exit + _Swap._enter).inMicroseconds;
    Widget layer(bool visible, Widget child) => IgnorePointer(
      ignoring: !visible,
      child: ExcludeSemantics(
        excluding: !visible,
        child: AnimatedOpacity(
          opacity: visible ? 1 : 0,
          duration: _Swap._exit + _Swap._enter,
          // 現れる側は、消える側が消えきるまで待つ
          curve: Interval(
            visible ? exitEnds : 0,
            visible ? 1 : exitEnds,
            curve: Easing.standard,
          ),
          child: child,
        ),
      ),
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

  /// Slack アカウントの列。無ければ null
  final _SlackColumn? slack;

  /// 行ごとの、使えない値の理由
  final List<List<String>> problems;

  const _Rows({
    super.key,
    required this.start,
    required this.rows,
    required this.names,
    required this.slack,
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
              _ListItem(
                leading: Text('${start + index}'),
                title: name,
                details: [
                  if (slack?.imports[index].slackUserId case final slackUserId?)
                    SlackMemberLabel(
                      slackUserId: slackUserId,
                      slackMember: slack!.slackMembers.items
                          .where((m) => m.slackUserId == slackUserId)
                          .firstOrNull,
                    ),
                ],
              ),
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
