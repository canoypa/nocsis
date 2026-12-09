import 'dart:convert';

import 'package:chopper/chopper.dart' show Response;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/notice_text.dart';
import 'package:nocsis/components/page_body.dart';
import 'package:nocsis/components/segmented_list.dart';
import 'package:nocsis/components/skeleton.dart';
import 'package:nocsis/features/console/calendar/group_calendars_provider.dart';
import 'package:nocsis/generated/api_client/api.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/current_group_id.dart';
import 'package:riverpod_annotation/experimental/scope.dart';

@Dependencies([currentGroupId])
class ConsoleCalendarPage extends ConsumerStatefulWidget {
  const ConsoleCalendarPage({super.key});

  @override
  ConsumerState<ConsoleCalendarPage> createState() =>
      _ConsoleCalendarPageState();
}

class _ConsoleCalendarPageState extends ConsumerState<ConsoleCalendarPage> {
  /// 保存しようとして読めなかったときの、入力したカレンダーを読めるか
  ({String groupId, GroupCalendars calendars})? _rejected;

  @override
  Widget build(BuildContext context) {
    final groupId = ref.watch(currentGroupIdProvider);
    final calendars = ref.watch(groupCalendarsProvider(groupId));
    final rejected = _rejected?.groupId == groupId
        ? _rejected!.calendars
        : null;

    return PageBody(
      title: 'カレンダー',
      description: '授業とイベントを管理します。',
      children: [
        PageSection(
          title: 'Google カレンダー',
          children: [
            const Text(
              '授業とイベントの Google カレンダーを下のサービスアカウントに共有すると、教室の画面とホームに表示できます。カレンダー ID は、Google カレンダーの設定の「カレンダーの統合」にあります。',
            ),
            if (calendars case AsyncValue(hasError: true, hasValue: false))
              const NoticeText('カレンダーの設定を読み込めませんでした。')
            else
              SegmentedList(
                children: [
                  _ReaderAccount(email: calendars.value?.readerEmail),
                  // グループを切り替えたら、前のグループの入力を残さない
                  _CalendarForm(
                    key: ValueKey(groupId),
                    groupId: groupId,
                    calendars: calendars.value,
                    onSaved: () => setState(() => _rejected = null),
                    onRejected: (result) => setState(
                      () => _rejected = (groupId: groupId, calendars: result),
                    ),
                  ),
                  _CalendarChecks(
                    calendars: calendars.isLoading
                        ? null
                        : rejected ?? calendars.value,
                    onCheck: calendars.isLoading
                        ? null
                        : () {
                            setState(() => _rejected = null);
                            ref.invalidate(groupCalendarsProvider(groupId));
                          },
                  ),
                ],
              ),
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

class _CalendarForm extends ConsumerStatefulWidget {
  final String groupId;

  /// 読み込みが終わるまでは null
  final GroupCalendars? calendars;

  final VoidCallback onSaved;

  /// 読めないカレンダーがあって保存できなかったときに、それぞれを読めるかを受け取る
  final ValueChanged<GroupCalendars> onRejected;

  const _CalendarForm({
    super.key,
    required this.groupId,
    required this.calendars,
    required this.onSaved,
    required this.onRejected,
  });

  @override
  ConsumerState<_CalendarForm> createState() => _CalendarFormState();
}

class _CalendarFormState extends ConsumerState<_CalendarForm> {
  late final _classes = TextEditingController(
    text: widget.calendars?.classes.calendarId,
  );
  late final _events = TextEditingController(
    text: widget.calendars?.events.calendarId,
  );
  bool _submitting = false;

  /// 保存しようとして読めなかった欄
  ({bool classes, bool events}) _unreadable = (classes: false, events: false);

  bool get _changed {
    final calendars = widget.calendars;
    return calendars != null &&
        (_classes.text.trim() != calendars.classes.calendarId ||
            _events.text.trim() != calendars.events.calendarId);
  }

  bool get _canSubmit =>
      !_submitting &&
      _changed &&
      _classes.text.trim().isNotEmpty &&
      _events.text.trim().isNotEmpty;

  @override
  void didUpdateWidget(_CalendarForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 確かめ直したときは、入力中の文字を上書きしない
    final calendars = widget.calendars;
    if (oldWidget.calendars == null && calendars != null) {
      _classes.text = calendars.classes.calendarId;
      _events.text = calendars.events.calendarId;
    }
  }

  @override
  void dispose() {
    _classes.dispose();
    _events.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _submitting = true;
      _unreadable = (classes: false, events: false);
    });
    final messenger = ScaffoldMessenger.of(context);

    Response<GroupCalendars>? response;
    try {
      final client = await ref.read(apiClientProvider.future);
      response = await client.apiV1GroupsGroupIdCalendarsPut(
        groupId: widget.groupId,
        body: GroupCalendarsPutJson(
          classesCalendarId: _classes.text.trim(),
          eventsCalendarId: _events.text.trim(),
        ),
      );
    } catch (_) {
      response = null;
    }
    if (!mounted) return;

    if (response != null && response.isSuccessful) {
      _classes.text = _classes.text.trim();
      _events.text = _events.text.trim();
      widget.onSaved();
      ref.invalidate(groupCalendarsProvider(widget.groupId));
      messenger.showSnackBar(const SnackBar(content: Text('カレンダーを保存しました。')));
    } else if (response?.statusCode == 400) {
      final result = GroupCalendars.fromJson(
        jsonDecode(response!.bodyString) as Map<String, dynamic>,
      );
      _unreadable = (
        classes: !result.classes.readable,
        events: !result.events.readable,
      );
      widget.onRejected(result);
    } else {
      messenger.showSnackBar(
        const SnackBar(content: Text('カレンダーを保存できませんでした。')),
      );
    }

    setState(() => _submitting = false);
  }

  @override
  Widget build(BuildContext context) {
    const unreadable = 'サービスアカウントへの共有が必要です。';
    final enabled = widget.calendars != null && !_submitting;

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 16,
        children: [
          TextField(
            controller: _classes,
            enabled: enabled,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: '授業のカレンダー ID',
              errorText: _unreadable.classes ? unreadable : null,
            ),
          ),
          TextField(
            controller: _events,
            enabled: enabled,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _canSubmit ? _submit() : null,
            decoration: InputDecoration(
              labelText: 'イベントのカレンダー ID',
              errorText: _unreadable.events ? unreadable : null,
            ),
          ),
          FilledButton(
            onPressed: _canSubmit ? _submit : null,
            child: const Text('保存'),
          ),
        ],
      ),
    );
  }
}

/// カレンダーを、共有先で読めるか
class _CalendarChecks extends StatelessWidget {
  /// 確かめている間は null
  final GroupCalendars? calendars;

  /// 確かめている間は null
  final VoidCallback? onCheck;

  const _CalendarChecks({required this.calendars, required this.onCheck});

  @override
  Widget build(BuildContext context) {
    final calendars = this.calendars;

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 16,
        children: [
          OutlinedButton.icon(
            onPressed: onCheck,
            icon: calendars == null
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Symbols.fact_check),
            label: Text(calendars == null ? '確認中' : '共有を確認'),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              _Check(
                readable: calendars?.classes.readable,
                name: '授業',
                use: 'その日の時間割を、教室の画面とホームに表示します。',
              ),
              _Check(
                readable: calendars?.events.readable,
                name: 'イベント',
                use: '行事などの予定を、教室の画面とホームに表示し、Slack で知らせます。',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Check extends StatelessWidget {
  /// 確かめている間は null
  final bool? readable;
  final String name;
  final String use;

  const _Check({required this.readable, required this.name, required this.use});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        Icon(
          switch (readable) {
            null => Symbols.radio_button_unchecked,
            true => Symbols.check_circle,
            false => Symbols.cancel,
          },
          size: 20,
          color: switch (readable) {
            null => colorScheme.onSurfaceVariant,
            true => colorScheme.primary,
            false => colorScheme.error,
          },
          semanticLabel: switch (readable) {
            null => null,
            true => '読めます',
            false => '読めません',
          },
        ),
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: name,
                  style: const TextStyle(fontWeight: FontWeight.w500),
                ),
                const TextSpan(text: '  '),
                TextSpan(text: use),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
