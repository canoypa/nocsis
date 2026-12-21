import 'package:chopper/chopper.dart' as chopper;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/problem_notice.dart';
import 'package:nocsis/core/dialog.dart';
import 'package:nocsis/features/console/dayduty/day_changes.dart';
import 'package:nocsis/features/console/dayduty/day_events.dart';
import 'package:nocsis/features/console/dayduty/rules/rules_page.dart';
import 'package:nocsis/features/console/dayduty/rules/rules_provider.dart';
import 'package:nocsis/features/console/dayduty/schedule_provider.dart';
import 'package:nocsis/features/console/dayduty/undo_problem_provider.dart';
import 'package:nocsis/generated/api_client/api.swagger.dart';
import 'package:nocsis/routes/router.dart';

/// 予定の1日を押して開くシート。その日に起きたことを番が来た順に縦に並べ、最後に日直を置く。
/// その下に、その日の日直を変える操作を出す。
///
/// 操作は押すとすぐ送り、成功すればシートを閉じて、取り消せる SnackBar を出す。元に戻せるので、
/// 前に確認は求めない (SmartHR の削除ダイアログ「元に戻せる場合は処理前の確認は必要ありません」)。
/// 別の画面を開く操作は、シートを閉じてから [onOpen] に開く URL を渡す
class DaySheet extends ConsumerStatefulWidget {
  final String groupId;
  final DateTime date;
  final ValueChanged<String> onOpen;

  const DaySheet({
    super.key,
    required this.groupId,
    required this.date,
    required this.onOpen,
  });

  @override
  ConsumerState<DaySheet> createState() => _DaySheetState();
}

class _DaySheetState extends ConsumerState<DaySheet> {
  bool _sending = false;
  bool _failed = false;

  String get _groupId => widget.groupId;

  /// [send] を送り、成功すればシートを閉じて [done] の文を SnackBar に出す
  Future<void> _change<T>(
    DaydutySend<T> send, {
    required String Function(T? body) done,
    DaydutySend<Object?>? Function(T? body)? undo,
  }) async {
    setState(() {
      _sending = true;
      _failed = false;
    });
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    container.read(daydutyUndoProblemProvider(_groupId).notifier).clear();
    chopper.Response<T>? response;
    final succeeded = await runDialogOperation(context, () async {
      response = await sendDaydutyChange(container, _groupId, send);
      return response != null;
    });
    if (!mounted) return;
    if (!succeeded) {
      setState(() {
        _sending = false;
        _failed = true;
      });
      return;
    }
    closeDialog(context);
    final body = response?.body;
    final reverse = undo?.call(body);
    showDaydutySnackBar(
      messenger,
      done(body),
      undo: reverse == null ? null : undoWith(container, _groupId, reverse),
    );
  }

  void _open(String location) {
    widget.onOpen(location);
    closeDialog(context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final days = ref.watch(scheduleProvider(_groupId)).value;
    final day = days == null ? null : dayOf(days, widget.date);
    final rules = ref.watch(daydutyRulesProvider(_groupId)).value;
    final members = day?.members ?? const [];
    final events = day?.events ?? const [];

    String? noDutyLabel(DayEvent event) {
      final rule = rules?.where((r) => r.id == event.rule?.id).firstOrNull;
      return rule == null ? event.rule?.summary : ruleLabel(rule);
    }

    final rows = [
      for (final event in events)
        _TimelineRow(
          icon: dayEventIcon(event.kind),
          title: dayEventText(event, noDutyLabel: noDutyLabel(event)),
          subtitle: dayEventResultText(event),
          trailing: switch (event.recordId) {
            final recordId? => TextButton(
              onPressed: _sending
                  ? null
                  : () => _change<Object?>(
                      deleteDaydutyRecord(_groupId, recordId),
                      done: (_) => _undoneText(event.kind),
                    ),
              child: const Text('取り消す'),
            ),
            null => null,
          },
          onTap: switch ((event.kind, event.rule?.id)) {
            (DayEventKind.unavailable, final ruleId?) => () => _open(
              EditDaydutyExclusionPageRoute(_groupId, ruleId).location,
            ),
            (DayEventKind.noDuty, final ruleId?) => () => _open(
              EditDaydutyNoDutyDayPageRoute(_groupId, ruleId).location,
            ),
            _ => null,
          },
        ),
      for (final member in members) _TimelineRow.duty(name: member.name),
    ];

    return SafeArea(
      minimum: const EdgeInsets.only(bottom: 16),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 16,
                children: [
                  Text(
                    monthDayWeekday(widget.date),
                    style: theme.textTheme.titleLarge,
                  ),
                  if (_failed) const ProblemNotice(autofocus: true),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, row) in rows.indexed)
                    row.copyWith(first: i == 0, last: i == rows.length - 1),
                ],
              ),
            ),
            if (day != null && day.editable) ...[
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
                child: Text(
                  '日直の変更',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
              ..._actions(day),
            ],
          ],
        ),
      ),
    );
  }

  /// 操作の名前には目的語を入れ、補足にはその操作でこの日の日直が誰になるかを書く
  List<Widget> _actions(DaydutyDays$Days$Item day) {
    String? becomes(String? name) => name == null ? null : 'この日の日直は$nameになります。';
    final enabled = !_sending;

    return [
      for (final member in day.members) ...[
        _ActionTile(
          icon: Symbols.redo,
          title: '${member.name}を今回だけスキップする',
          subtitle: becomes(member.ifSkipped?.name),
          onTap: enabled
              ? () => _change<DaydutyRecord>(
                  (client) => client.apiV1GroupsGroupIdDaydutyRecordsPost(
                    groupId: _groupId,
                    body: ApiV1GroupsGroupIdDaydutyRecordsPost$RequestBody(
                      kind: ApiV1GroupsGroupIdDaydutyRecordsPost$RequestBodyKind
                          .skip,
                      date: widget.date,
                      member: member.id,
                    ),
                  ),
                  done: (_) => '${member.name}をスキップしました',
                  undo: (record) => record == null
                      ? null
                      : deleteDaydutyRecord(_groupId, record.id),
                )
              : null,
        ),
        _ActionTile(
          icon: Symbols.perm_contact_calendar,
          title: '${member.name}の日直をしない日に設定する',
          subtitle: becomes(member.ifUnavailable?.name),
          onTap: enabled
              ? () => _change<DaydutyRule>(
                  (client) => client.apiV1GroupsGroupIdDaydutyRulesPost(
                    groupId: _groupId,
                    body: DaydutyRuleInput(
                      member: member.id,
                      start: DaydutyRuleInput$Start(date: widget.date),
                      // 時間で足すと、夏時間のある時間帯の端末で日がずれる
                      end: DaydutyRuleInput$End(
                        date: DateTime(
                          widget.date.year,
                          widget.date.month,
                          widget.date.day + 1,
                        ),
                      ),
                    ),
                  ),
                  done: (_) => '日直をしない日に設定しました',
                  undo: (rule) => rule == null
                      ? null
                      : deleteDaydutyRule(_groupId, rule.id),
                )
              : null,
        ),
        _ActionTile(
          icon: Symbols.swap_horiz,
          title: '${member.name}をほかの日の人と入れ替える',
          subtitle: '選んだ人と順番が入れ替わります。',
          onTap: enabled
              ? () => _open(
                  DaydutySwapDialogRoute(
                    _groupId,
                    scheduleDateParam(widget.date),
                  ).location,
                )
              : null,
        ),
      ],
      if (day.members.isEmpty && day.ifAdded != null)
        _ActionTile(
          icon: Symbols.add,
          title: 'この日に日直を追加する',
          subtitle: becomes(day.ifAdded?.name),
          onTap: enabled
              ? () => _change<DaydutyRecord>(
                  (client) => client.apiV1GroupsGroupIdDaydutyRecordsPost(
                    groupId: _groupId,
                    body: ApiV1GroupsGroupIdDaydutyRecordsPost$RequestBody(
                      kind: ApiV1GroupsGroupIdDaydutyRecordsPost$RequestBodyKind
                          .add,
                      date: widget.date,
                    ),
                  ),
                  done: (_) => '日直を追加しました',
                  undo: (record) => record == null
                      ? null
                      : deleteDaydutyRecord(_groupId, record.id),
                )
              : null,
        ),
    ];
  }
}

/// 行の「取り消す」で戻したときの知らせ。ここには「取り消す」を付けない。戻したことを知らせるだけの SnackBar は
/// 操作を持たない (Gmail の「操作を元に戻しました」と同じ)。戻した変更は、同じ操作をもう一度すれば入れ直せる
String _undoneText(DayEventKind kind) => switch (kind) {
  DayEventKind.skip => 'スキップを取り消しました',
  DayEventKind.swap => '入れ替えを取り消しました',
  DayEventKind.add => '日直の追加を取り消しました',
  _ => '取り消しました',
};

/// 日直の変更の操作。別の画面を開く行と同じく、行全体を押す
class _ActionTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;

  const _ActionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final subtitle = this.subtitle;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 24),
      leading: Icon(icon),
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle),
      onTap: onTap,
    );
  }
}

/// 縦の線でつないだ1行。丸の中のアイコンは何が起きたか、塗った丸はその日の日直
class _TimelineRow extends StatelessWidget {
  static const _railWidth = 40.0;
  static const _circle = 32.0;

  /// 日直の行では null
  final IconData? icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool first;
  final bool last;

  const _TimelineRow({
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.first = false,
    this.last = false,
  });

  const _TimelineRow.duty({required String name})
    : this(icon: null, title: name);

  _TimelineRow copyWith({required bool first, required bool last}) =>
      _TimelineRow(
        icon: icon,
        title: title,
        subtitle: subtitle,
        trailing: trailing,
        onTap: onTap,
        first: first,
        last: last,
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final subtitle = this.subtitle;
    final trailing = this.trailing;
    final icon = this.icon;
    // 丸の中心を、1行目の文字の中心にそろえる
    const center = 8.0 + 12.0;

    final rail = SizedBox(
      width: _railWidth,
      child: Stack(
        children: [
          if (!first)
            Positioned(
              left: _railWidth / 2 - 0.5,
              width: 1,
              top: 0,
              height: center,
              child: ColoredBox(color: colors.outlineVariant),
            ),
          if (!last)
            Positioned(
              left: _railWidth / 2 - 0.5,
              width: 1,
              top: center,
              bottom: 0,
              child: ColoredBox(color: colors.outlineVariant),
            ),
          Positioned(
            top: center - _circle / 2,
            left: (_railWidth - _circle) / 2,
            width: _circle,
            height: _circle,
            child: Center(
              child: icon == null
                  ? Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        color: colors.primary,
                        shape: BoxShape.circle,
                      ),
                    )
                  : Container(
                      width: _circle,
                      height: _circle,
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerLow,
                        shape: BoxShape.circle,
                        border: Border.all(color: colors.outlineVariant),
                      ),
                      child: Icon(
                        icon,
                        size: 18,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );

    return InkWell(
      onTap: onTap,
      child: IntrinsicHeight(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              rail,
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: theme.textTheme.bodyLarge),
                      if (subtitle != null)
                        Text(
                          subtitle,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (trailing != null) Center(child: trailing),
            ],
          ),
        ),
      ),
    );
  }
}
