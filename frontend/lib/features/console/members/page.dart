import 'package:nocsis/providers/me.dart';
import 'package:nocsis/features/console/members/delete_teachers_dialog.dart';
import 'package:go_router/go_router.dart';
import 'package:nocsis/core/in_app_navigation.dart';
import 'package:nocsis/routes/router.dart';
import 'package:nocsis/features/console/members/member_builder.dart';
import 'package:nocsis/features/console/members/edit_dialog.dart';
import 'package:nocsis/features/console/members/import_dialog.dart';
import 'package:nocsis/features/console/members/delete_dialog.dart';
import 'package:nocsis/features/console/members/add_dialog.dart';
import 'package:nocsis/core/dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/empty_list.dart';
import 'package:nocsis/components/notice_text.dart';
import 'package:nocsis/components/page_body.dart';
import 'package:nocsis/components/skeleton.dart';
import 'package:nocsis/core/api_client/member_move.dart';
import 'package:nocsis/core/window_size_class.dart';
import 'package:nocsis/generated/api_client/api.swagger.dart';
import 'package:nocsis/features/console/members/slack_account_cell.dart';
import 'package:nocsis/features/console/members/slack_provider.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/current_group_id.dart';
import 'package:nocsis/features/console/members/members_provider.dart';
import 'package:nocsis/features/console/members/selected_members.dart';
import 'package:nocsis/features/console/members/member_delete_selection_provider.dart';
import 'package:nocsis/features/console/members/selected_teachers.dart';
import 'package:nocsis/features/console/members/teacher_delete_selection_provider.dart';
import 'package:nocsis/features/console/members/teachers_provider.dart';
import 'package:riverpod_annotation/experimental/scope.dart';

@Dependencies([currentGroupId])
class ConsoleMemberPage extends ConsumerWidget {
  const ConsoleMemberPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groupId = ref.watch(currentGroupIdProvider);
    final members = ref.watch(membersProvider(groupId));
    final selection = ref.watch(memberDeleteSelectionProvider(groupId));
    final slackConnected =
        ref.watch(connectedSlackMembersProvider(groupId)) != null;

    return PageBody(
      title: 'メンバー',
      children: [
        PageSection(
          title: '生徒',
          children: [
            // 削除の選択中はアイコンボタンが並び、ボタンより高い。
            // 切り替えで表が上下に動かないよう、同じ高さの中で縦の中央に置く
            ConstrainedBox(
              constraints: BoxConstraints(minHeight: _targetSize(context)),
              child: Align(
                alignment: Alignment.centerLeft,
                child: selection == null
                    ? _Actions(
                        groupId: groupId,
                        canDelete: members.value?.isNotEmpty ?? false,
                      )
                    : _DeleteActions(
                        count: selectedMembers(
                          members.value ?? const [],
                          selection,
                        ).length,
                        onCancel: ref
                            .read(
                              memberDeleteSelectionProvider(groupId).notifier,
                            )
                            .cancel,
                        onDelete: () => showHistoryDialog(
                          context,
                          builder: (_) => DeleteMembersDialog(groupId: groupId),
                        ),
                      ),
              ),
            ),
            switch (members) {
              AsyncValue(:final value?) when value.isEmpty => const EmptyList(
                'まだいません。',
              ),
              AsyncValue(:final value?) => _MemberList(
                groupId: groupId,
                members: value,
                selection: selection,
                slackConnected: slackConnected,
              ),
              AsyncError() => const NoticeText('生徒を読み込めませんでした。'),
              _ => _ListSkeleton(
                withNumber: true,
                withSlack: _showsSlack(context) && slackConnected,
                actionCount: 2,
              ),
            },
          ],
        ),
        _TeacherSection(groupId: groupId, slackConnected: slackConnected),
      ],
    );
  }
}

class _Actions extends ConsumerWidget {
  final String groupId;

  /// 生徒がいないときや読み込めていないときは、選ぶ相手がいないので削除のモードに入れない
  final bool canDelete;

  const _Actions({required this.groupId, required this.canDelete});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 狭い幅では3つが1行に収まらないので、文字だけにする (ボタンのアイコンは任意)
    final withIcons = context.windowSizeClass >= .medium;
    Widget? icon(IconData data) => withIcons ? Icon(data) : null;

    // 追加の2つは左にまとめ、削除は右端に離す。収まらない幅では、追加の2つが折り返す
    return Row(
      spacing: 8,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.tonalIcon(
                onPressed: () => showHistoryDialog(
                  context,
                  builder: (_) => AddMemberDialog(groupId: groupId),
                ),
                icon: icon(Symbols.person_add),
                label: const Text('追加'),
              ),
              OutlinedButton.icon(
                onPressed: () => showHistoryDialog(
                  context,
                  builder: (_) => ImportMembersDialog(groupId: groupId),
                ),
                icon: icon(Symbols.upload_file),
                label: const Text('CSV で一括追加'),
              ),
            ],
          ),
        ),
        _StartDeleteButton(
          withIcon: withIcons,
          onPressed: canDelete
              ? () => ref
                    .read(memberDeleteSelectionProvider(groupId).notifier)
                    .start()
              : null,
        ),
      ],
    );
  }
}

/// 削除のモードの操作。生徒と先生で、選んだものの持ち方と確かめるダイアログだけが違う
class _DeleteActions extends StatelessWidget {
  /// 選んでいる人のうち、今の一覧にいる人数
  final int count;

  final VoidCallback onCancel;

  /// 確かめるダイアログを開く
  final VoidCallback onDelete;

  const _DeleteActions({
    required this.count,
    required this.onCancel,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Row(
      spacing: 8,
      children: [
        IconButton(
          onPressed: onCancel,
          tooltip: 'キャンセル',
          icon: const Icon(Symbols.close),
        ),
        Expanded(child: Text('$count人を選択中', style: textTheme.titleMedium)),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: colorScheme.error,
            foregroundColor: colorScheme.onError,
          ),
          onPressed: count == 0 ? null : onDelete,
          icon: const Icon(Symbols.delete),
          label: const Text('削除'),
        ),
      ],
    );
  }
}

/// 削除のモードに入るボタン
class _StartDeleteButton extends StatelessWidget {
  /// 追加のボタンとそろえる
  final bool withIcon;
  final VoidCallback? onPressed;

  const _StartDeleteButton({required this.withIcon, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        foregroundColor: colorScheme.error,
        side: BorderSide(color: colorScheme.error),
      ),
      onPressed: onPressed,
      icon: withIcon ? const Icon(Symbols.delete) : null,
      label: const Text('削除'),
    );
  }
}

/// 押せる部品の大きさ。IconButton や Checkbox と同じく、画面の密度 (デスクトップでは詰める) に合わせる
double _targetSize(BuildContext context) =>
    kMinInteractiveDimension +
    Theme.of(context).visualDensity.baseSizeAdjustment.dx;

/// Slack アカウントの列を表に出せる幅か。M3 は狭い幅では出す情報を減らす。名前の幅を残し、Slack アカウントは編集で見る
bool _showsSlack(BuildContext context) => context.windowSizeClass >= .medium;

/// 表の1行の並び。見出しの行とメンバーの行、生徒の表と先生の表で列の位置をそろえるため、並べ方はここだけが決める。
///
/// 見える端 (文字、アイコンの 24dp の枠、チェックボックスの枠) を、カードの端から 16dp に置く。
/// 押せる部品は見える部分の外に余白を持つ (押せる範囲の中央に 24dp のアイコン) ので、その分を行の余白から引く。
/// M3 のトップアプリバーが、4dp の余白と 48dp の押せる範囲でアイコンを 16dp に置くのと同じ考え方
class _TableRow extends StatelessWidget {
  static const _inset = 16.0;

  final double height;
  final Widget? checkbox;

  /// 出席番号の列。先生の表には無い
  final Widget? number;
  final Widget name;

  /// Slack アカウントの列。見出しと生徒の行の両方に渡すか、両方に渡さない
  final Widget? slack;
  final Widget? actions;

  /// 操作の列に並べる押せる部品の数。生徒は編集とつまみの2つ、先生は編集だけ
  final int actionCount;

  const _TableRow({
    required this.height,
    this.checkbox,
    this.number,
    required this.name,
    this.slack,
    this.actions,
    this.actionCount = 2,
  });

  @override
  Widget build(BuildContext context) {
    final checkbox = this.checkbox;
    final number = this.number;
    final target = _targetSize(context);

    return Container(
      height: height,
      padding: EdgeInsets.only(
        left: checkbox == null ? _inset : _inset - (target - 18) / 2,
        right: _inset - (target - 24) / 2,
      ),
      child: Row(
        spacing: 16,
        children: [
          if (checkbox != null) SizedBox(width: target, child: checkbox),
          if (number != null) SizedBox(width: 40, child: number),
          Expanded(child: name),
          if (slack != null) SizedBox(width: 200, child: slack),
          // 削除の選択中も空けておき、列が横に動かないようにする
          SizedBox(width: target * actionCount, child: actions),
        ],
      ),
    );
  }
}

/// 表の見出しの行。生徒の表と先生の表、読み込み中の表で同じものを出す
class _TableHeading extends StatelessWidget {
  final Widget? checkbox;

  /// 出席番号の列を出すか
  final bool withNumber;

  /// Slack アカウントの列を出すか
  final bool withSlack;

  final int actionCount;

  const _TableHeading({
    this.checkbox,
    required this.withNumber,
    required this.withSlack,
    required this.actionCount,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final headingStyle = Theme.of(context).textTheme.titleSmall
        ?.copyWith(color: colorScheme.onSurfaceVariant);

    return ColoredBox(
      color: colorScheme.surfaceContainerLow,
      child: _TableRow(
        height: 48,
        checkbox: checkbox,
        number: withNumber ? Text('番号', style: headingStyle) : null,
        name: Text('名前', style: headingStyle),
        slack: withSlack ? Text(slackAccountLabel, style: headingStyle) : null,
        actionCount: actionCount,
      ),
    );
  }
}

/// 読み込み中の表。見出しの行はそのまま出し、行だけを skeleton にする
class _ListSkeleton extends StatelessWidget {
  /// 出席番号の列を出すか
  final bool withNumber;

  /// Slack アカウントの列を出すか
  final bool withSlack;

  final int actionCount;

  const _ListSkeleton({
    required this.withNumber,
    required this.withSlack,
    required this.actionCount,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Card.outlined(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          _TableHeading(
            withNumber: withNumber,
            withSlack: withSlack,
            actionCount: actionCount,
          ),
          Skeleton(
            child: Column(
              children: [
                for (final width in [120.0, 100.0, 140.0])
                  DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border(
                        top: BorderSide(color: colorScheme.outlineVariant),
                      ),
                    ),
                    child: _TableRow(
                      height: 52,
                      number: withNumber
                          ? const Align(
                              alignment: Alignment.centerLeft,
                              child: SkeletonBlock(width: 16, height: 16),
                            )
                          : null,
                      name: Align(
                        alignment: Alignment.centerLeft,
                        child: SkeletonBlock(width: width),
                      ),
                      slack: withSlack
                          ? const Align(
                              alignment: Alignment.centerLeft,
                              child: SkeletonBlock(width: 120),
                            )
                          : null,
                      actionCount: actionCount,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 並べ替えは画面を先に動かし、保存に失敗したら読み込み直して戻す
class _MemberList extends ConsumerStatefulWidget {
  final String groupId;
  final List<Member> members;
  final Set<String>? selection;

  /// Slack と連携しているか
  final bool slackConnected;

  const _MemberList({
    required this.groupId,
    required this.members,
    required this.selection,
    required this.slackConnected,
  });

  @override
  ConsumerState<_MemberList> createState() => _MemberListState();
}

class _MemberListState extends ConsumerState<_MemberList> {
  late List<Member> _members = widget.members;
  final _listKey = GlobalKey();

  /// 保存を待っている動き。続けて並べ替えたときに、前の保存を追い越して送らないよう順に送る
  Future<void> _saving = Future.value();
  var _pending = 0;

  /// 待っている動きのうち、前のものが保存できなかったか。
  /// 後のものは前の動きを当てた並びを見て決めたので、送らずに読み直す
  var _failed = false;

  @override
  void didUpdateWidget(_MemberList oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 保存の途中に読み直した一覧は、画面の順より古い
    if (_pending == 0 && widget.members != oldWidget.members) {
      _members = widget.members;
    }
  }

  void _reorder(int oldIndex, int newIndex) {
    final reordered = [..._members];
    final moved = reordered.removeAt(oldIndex);
    reordered.insert(newIndex, moved);
    setState(() => _members = reordered);
    // 番号ではなく前の人で指す。ほかの人が足していても、見ていた並びのとおりに置ける
    final move = MemberMove(
      id: moved.id,
      after: newIndex == 0 ? null : reordered[newIndex - 1].id,
    );

    _pending++;
    // 順番が来たときには画面を離れているかもしれないので、使うものは今のうちに取る
    final messenger = ScaffoldMessenger.of(context);
    final client = ref.read(apiClientProvider.future);
    _saving = _saving.then((_) => _save(move, messenger, client));
  }

  Future<void> _save(
    MemberMove move,
    ScaffoldMessengerState messenger,
    Future<Api> clientFuture,
  ) async {
    if (!_failed) {
      bool succeeded;
      try {
        final client = await clientFuture;
        final response = await client.apiV1GroupsGroupIdMembersOrderPatch(
          groupId: widget.groupId,
          body: MembersOrderJson(moves: [move]),
        );
        succeeded = response.isSuccessful;
      } catch (_) {
        succeeded = false;
      }
      if (!succeeded) {
        _failed = true;
        if (messenger.mounted) {
          messenger.showSnackBar(
            const SnackBar(content: Text('並べ替えを保存できませんでした。')),
          );
        }
      }
    }
    _pending--;
    if (_pending > 0) return;
    _failed = false;
    if (!mounted) return;
    // 送り終えてから読み直す。途中で読み直すと、画面が前の順に戻る
    ref.invalidate(membersProvider(widget.groupId));
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final selection = widget.selection;
    final notifier = ref.read(
      memberDeleteSelectionProvider(widget.groupId).notifier,
    );

    final selectedCount = selection == null
        ? 0
        : selectedMembers(_members, selection).length;
    final allSelected = selectedCount == _members.length;
    final heading = _TableHeading(
      checkbox: selection == null
          ? null
          : Checkbox(
              tristate: true,
              value: selectedCount == 0
                  ? false
                  : allSelected
                  ? true
                  : null,
              // 一部だけ選んでいるときは、すべて選ぶ
              onChanged: (_) => notifier.selectAll(
                allSelected ? const [] : _members.map((m) => m.id),
              ),
            ),
      withNumber: true,
      withSlack: _showsSlack(context) && widget.slackConnected,
      actionCount: 2,
    );

    return Card.outlined(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          heading,
          ReorderableListView(
            key: _listKey,
            dragBoundaryProvider: (_) => _RowBoundary(_listKey),
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            onReorderItem: _reorder,
            children: [
              for (final (index, member) in _members.indexed)
                DecoratedBox(
                  key: ValueKey(member.id),
                  decoration: BoxDecoration(
                    border: Border(
                      top: BorderSide(color: colorScheme.outlineVariant),
                    ),
                  ),
                  child: Material(
                    color: selection?.contains(member.id) ?? false
                        ? colorScheme.secondaryContainer
                        : Colors.transparent,
                    child: InkWell(
                      onTap: selection == null
                          ? null
                          : () => notifier.toggle(member.id),
                      child: _TableRow(
                        height: 52,
                        checkbox: selection == null
                            ? null
                            : Checkbox(
                                value: selection.contains(member.id),
                                onChanged: (_) => notifier.toggle(member.id),
                              ),
                        number: Text(
                          '${index + 1}',
                          style: textTheme.bodyLarge?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                        name: Text(
                          member.name,
                          style: textTheme.bodyLarge,
                          overflow: TextOverflow.ellipsis,
                        ),
                        slack: _showsSlack(context) && widget.slackConnected
                            ? SlackAccountCell(
                                groupId: widget.groupId,
                                memberId: member.id,
                              )
                            : null,
                        actions: selection != null
                            ? null
                            : Row(
                                children: [
                                  IconButton(
                                    tooltip: '編集',
                                    onPressed: () => showHistoryDialog(
                                      context,
                                      builder: (_) => MemberBuilder(
                                        groupId: widget.groupId,
                                        memberId: member.id,
                                        builder: (member) => EditMemberDialog(
                                          groupId: widget.groupId,
                                          member: member,
                                        ),
                                      ),
                                    ),
                                    icon: const Icon(Symbols.edit),
                                  ),
                                  ReorderableDragStartListener(
                                    index: index,
                                    child: MouseRegion(
                                      cursor: SystemMouseCursors.grab,
                                      child: SizedBox.square(
                                        dimension: _targetSize(context),
                                        child: const Icon(
                                          Symbols.drag_indicator,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// ドラッグした行を、一覧の枠の中に留める。
///
/// 下は、末尾の行の下まで1行ぶん出られるようにする。Flutter の並べ替えは、末尾へ素早く動かしたとき、
/// 行の上端が末尾の行の下端を越えないと末尾に入れないため。
class _RowBoundary extends DragBoundaryDelegate<Rect> {
  _RowBoundary(this.listKey);

  /// 枠はドラッグを始めたときに一度だけ作られるので、ドラッグ中にページが動いても追えるよう、毎回読む
  final GlobalKey listKey;

  Rect? get _list {
    final box = listKey.currentContext?.findRenderObject() as RenderBox?;
    return box == null || !box.attached
        ? null
        : box.localToGlobal(Offset.zero) & box.size;
  }

  @override
  bool isWithinBoundary(Rect draggedObject) =>
      nearestPositionWithinBoundary(draggedObject) == draggedObject;

  @override
  Rect nearestPositionWithinBoundary(Rect draggedObject) {
    final list = _list;
    if (list == null) return draggedObject;
    return draggedObject.translate(
      0,
      draggedObject.top.clamp(list.top, list.bottom + 1) - draggedObject.top,
    );
  }
}

/// 先生の区画。日直に選ばれないので、出席番号も並べ替えも無い
class _TeacherSection extends ConsumerWidget {
  final String groupId;

  /// Slack と連携しているか
  final bool slackConnected;

  const _TeacherSection({required this.groupId, required this.slackConnected});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final teachers = ref.watch(teachersProvider(groupId));
    final selection = ref.watch(teacherDeleteSelectionProvider(groupId));
    final notifier = ref.read(teacherDeleteSelectionProvider(groupId).notifier);

    return PageSection(
      title: '先生',
      children: [
        // 生徒の区画と同じく、削除の選択中に表が上下に動かないようにする
        ConstrainedBox(
          constraints: BoxConstraints(minHeight: _targetSize(context)),
          child: Align(
            alignment: Alignment.centerLeft,
            child: selection == null
                ? _TeacherActions(
                    groupId: groupId,
                    canDelete: teachers.value?.isNotEmpty ?? false,
                  )
                : _DeleteActions(
                    count: selectedTeachers(
                      teachers.value ?? const [],
                      selection,
                    ).length,
                    onCancel: notifier.cancel,
                    onDelete: () => showHistoryDialog(
                      context,
                      builder: (_) => DeleteTeachersDialog(groupId: groupId),
                    ),
                  ),
          ),
        ),
        switch (teachers) {
          AsyncValue(:final value?) when value.isEmpty => const EmptyList(
            'まだいません。',
          ),
          AsyncValue(:final value?) => _TeacherList(
            groupId: groupId,
            teachers: value,
            selection: selection,
            slackConnected: slackConnected,
          ),
          AsyncError() => const NoticeText('先生を読み込めませんでした。'),
          _ => _ListSkeleton(
            withNumber: false,
            withSlack: _showsSlack(context) && slackConnected,
            actionCount: 1,
          ),
        },
      ],
    );
  }
}

class _TeacherActions extends ConsumerWidget {
  final String groupId;

  /// 先生がいないときや読み込めていないときは、選ぶ相手がいないので削除のモードに入れない
  final bool canDelete;

  const _TeacherActions({required this.groupId, required this.canDelete});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 生徒の区画のボタンとそろえる
    final withIcons = context.windowSizeClass >= .medium;
    Widget? icon(IconData data) => withIcons ? Icon(data) : null;
    // 追加のダイアログの URL を開けない相手には、ボタンを出さない
    final canAdd = watchGrantedPermissions(
      ref,
      groupId,
    ).contains(Permission.memberCreate);

    return Row(
      spacing: 8,
      children: [
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: canAdd
                ? FilledButton.tonalIcon(
                    onPressed: () => context.go(
                      AddTeacherDialogRoute(groupId).location,
                      extra: openedInApp,
                    ),
                    icon: icon(Symbols.person_add),
                    label: const Text('追加'),
                  )
                : null,
          ),
        ),
        _StartDeleteButton(
          withIcon: withIcons,
          onPressed: canDelete
              ? () => ref
                    .read(teacherDeleteSelectionProvider(groupId).notifier)
                    .start()
              : null,
        ),
      ],
    );
  }
}

class _TeacherList extends ConsumerWidget {
  final String groupId;
  final List<Teacher> teachers;
  final Set<String>? selection;

  /// Slack と連携しているか
  final bool slackConnected;

  const _TeacherList({
    required this.groupId,
    required this.teachers,
    required this.selection,
    required this.slackConnected,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final selection = this.selection;
    final notifier = ref.read(teacherDeleteSelectionProvider(groupId).notifier);
    final showsSlack = _showsSlack(context) && slackConnected;
    // 編集のダイアログの URL を開けない相手には、ボタンを出さない
    final canEdit = watchGrantedPermissions(
      ref,
      groupId,
    ).contains(Permission.memberUpdate);

    final selectedCount = selection == null
        ? 0
        : selectedTeachers(teachers, selection).length;
    final allSelected = selectedCount == teachers.length;

    return Card.outlined(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          _TableHeading(
            checkbox: selection == null
                ? null
                : Checkbox(
                    tristate: true,
                    value: selectedCount == 0
                        ? false
                        : allSelected
                        ? true
                        : null,
                    // 一部だけ選んでいるときは、すべて選ぶ
                    onChanged: (_) => notifier.selectAll(
                      allSelected ? const [] : teachers.map((t) => t.id),
                    ),
                  ),
            withNumber: false,
            withSlack: showsSlack,
            actionCount: 1,
          ),
          for (final teacher in teachers)
            DecoratedBox(
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(color: colorScheme.outlineVariant),
                ),
              ),
              child: Material(
                color: selection?.contains(teacher.id) ?? false
                    ? colorScheme.secondaryContainer
                    : Colors.transparent,
                child: InkWell(
                  onTap: selection == null
                      ? null
                      : () => notifier.toggle(teacher.id),
                  child: _TableRow(
                    height: 52,
                    checkbox: selection == null
                        ? null
                        : Checkbox(
                            value: selection.contains(teacher.id),
                            onChanged: (_) => notifier.toggle(teacher.id),
                          ),
                    name: Text(
                      teacher.name,
                      style: textTheme.bodyLarge,
                      overflow: TextOverflow.ellipsis,
                    ),
                    slack: showsSlack
                        ? SlackAccountCell(
                            groupId: groupId,
                            memberId: teacher.id,
                          )
                        : null,
                    actionCount: 1,
                    actions: selection != null || !canEdit
                        ? null
                        : IconButton(
                            tooltip: '編集',
                            onPressed: () => context.go(
                              EditTeacherDialogRoute(
                                groupId,
                                teacher.id,
                              ).location,
                              extra: openedInApp,
                            ),
                            icon: const Icon(Symbols.edit),
                          ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
