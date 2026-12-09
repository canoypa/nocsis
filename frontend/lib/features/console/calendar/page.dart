import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/notice_text.dart';
import 'package:nocsis/components/page_body.dart';
import 'package:nocsis/components/segmented_list.dart';
import 'package:nocsis/components/skeleton.dart';
import 'package:nocsis/core/in_app_navigation.dart';
import 'package:nocsis/features/console/calendar/calendar_kind.dart';
import 'package:nocsis/features/console/calendar/group_calendars_provider.dart';
import 'package:nocsis/generated/api_client/api.swagger.dart';
import 'package:nocsis/providers/current_group_id.dart';
import 'package:nocsis/routes/router.dart';
import 'package:riverpod_annotation/experimental/scope.dart';

@Dependencies([currentGroupId])
class ConsoleCalendarPage extends ConsumerWidget {
  const ConsoleCalendarPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groupId = ref.watch(currentGroupIdProvider);
    final calendars = ref.watch(groupCalendarsProvider(groupId));
    final checked = calendars.isLoading ? null : calendars.value;

    return PageBody(
      title: 'カレンダー',
      description: '授業とイベントを管理します。',
      children: [
        PageSection(
          title: 'Google カレンダー',
          children: [
            const Text(
              '授業とイベントの Google カレンダーを下のサービスアカウントに共有すると、教室の画面とホームに表示できます。',
            ),
            if (calendars case AsyncValue(hasError: true, hasValue: false))
              const NoticeText('カレンダーの設定を読み込めませんでした。')
            else ...[
              SegmentedList(
                children: [
                  _ReaderAccount(email: calendars.value?.readerEmail),
                  for (final kind in CalendarKind.values)
                    _CalendarItem(
                      kind: kind,
                      calendar: calendars.value == null
                          ? null
                          : kind.of(calendars.value!),
                      checking: checked == null,
                      onTap: () => context.go(
                        ConsoleCalendarIdPageRoute(groupId, kind).location,
                        extra: openedInApp,
                      ),
                    ),
                ],
              ),
              OutlinedButton.icon(
                onPressed: checked == null
                    ? null
                    : () => ref.invalidate(groupCalendarsProvider(groupId)),
                icon: const Icon(Symbols.fact_check),
                label: const Text('権限を確認'),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

/// カレンダーを共有する先
class _ReaderAccount extends StatefulWidget {
  /// 読み込みが終わるまでは null
  final String? email;

  const _ReaderAccount({required this.email});

  @override
  State<_ReaderAccount> createState() => _ReaderAccountState();
}

class _ReaderAccountState extends State<_ReaderAccount> {
  /// 出ている「コピーしました」。もう一度押しても、同じ知らせを消して出し直さない
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _notice;

  Future<void> _copy(String email) async {
    await Clipboard.setData(ClipboardData(text: email));
    if (!mounted || _notice != null) return;

    final notice = (ScaffoldMessenger.of(context)..hideCurrentSnackBar())
        .showSnackBar(const SnackBar(content: Text('サービスアカウントをコピーしました')));
    setState(() => _notice = notice);
    await notice.closed;
    if (!mounted) return;
    setState(() => _notice = null);
  }

  @override
  Widget build(BuildContext context) {
    final email = widget.email;

    return ListTile(
      leading: const Icon(Symbols.share),
      title: const Text('共有先のサービスアカウント'),
      subtitle: email == null
          ? const Align(
              alignment: AlignmentDirectional.centerStart,
              child: Skeleton(child: SkeletonBlock(width: 280)),
            )
          : SelectableText(email),
      trailing: IconButton(
        tooltip: _notice != null ? 'コピーしました' : 'サービスアカウントをコピー',
        onPressed: email == null ? null : () => _copy(email),
        icon: Icon(_notice != null ? Symbols.check : Symbols.content_copy),
      ),
    );
  }
}

/// 読むカレンダー。押すと ID を変える画面へ進む
class _CalendarItem extends StatelessWidget {
  final CalendarKind kind;

  /// 読み込みが終わるまでは null
  final GroupCalendar? calendar;

  final bool checking;
  final VoidCallback onTap;

  const _CalendarItem({
    required this.kind,
    required this.calendar,
    required this.checking,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final calendar = this.calendar;
    final colorScheme = Theme.of(context).colorScheme;

    return ListTile(
      leading: const Icon(Symbols.calendar_month),
      title: Text('${kind.label}のカレンダー'),
      subtitle: switch (calendar) {
        null => const Align(
          alignment: AlignmentDirectional.centerStart,
          child: Skeleton(child: SkeletonBlock(width: 280)),
        ),
        GroupCalendar(readable: false) when !checking => Text(
          'サービスアカウントへの共有が必要です',
          style: TextStyle(color: colorScheme.error),
        ),
        _ => Text(calendar.calendarId),
      },
      trailing: checking
          ? const SizedBox.square(
              dimension: 20,
              child: Padding(
                padding: EdgeInsets.all(2),
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          : const Icon(Symbols.chevron_right),
      onTap: calendar == null ? null : onTap,
    );
  }
}
