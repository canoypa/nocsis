import 'dart:convert';

import 'package:chopper/chopper.dart' show Response;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/notice_text.dart';
import 'package:nocsis/components/page_body.dart';
import 'package:nocsis/components/subpage_scaffold.dart';
import 'package:nocsis/core/in_app_navigation.dart';
import 'package:nocsis/features/console/calendar/calendar_id/reader_account.dart';
import 'package:nocsis/features/console/calendar/calendar_kind.dart';
import 'package:nocsis/features/console/calendar/group_calendars_provider.dart';
import 'package:nocsis/generated/api_client/api.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/current_group_id.dart';
import 'package:nocsis/routes/router.dart';
import 'package:riverpod_annotation/experimental/scope.dart';

/// 読むカレンダーの ID を変える
@Dependencies([currentGroupId])
class CalendarIdPage extends ConsumerStatefulWidget {
  final CalendarKind kind;

  const CalendarIdPage({super.key, required this.kind});

  @override
  ConsumerState<CalendarIdPage> createState() => _CalendarIdPageState();
}

class _CalendarIdPageState extends ConsumerState<CalendarIdPage> {
  final _id = TextEditingController();
  bool _filled = false;
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _id.dispose();
    super.dispose();
  }

  void _back(String groupId) => leaveToParent(
    context,
    goParent: () => ConsoleCalendarPageRoute(groupId).go(context),
  );

  Future<void> _submit(String groupId) async {
    setState(() {
      _submitting = true;
      _error = null;
    });

    // 返事を待つ間に画面を離れても、一覧は読み直し、失敗は SnackBar で知らせる
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    String? error;
    try {
      final client = await container.read(apiClientProvider.future);
      final response = await client.apiV1GroupsGroupIdCalendarsKindPut(
        groupId: groupId,
        kind: switch (widget.kind) {
          CalendarKind.classes =>
            ApiV1GroupsGroupIdCalendarsKindPutKind.classes,
          CalendarKind.events => ApiV1GroupsGroupIdCalendarsKindPutKind.events,
        },
        body: GroupCalendarPutJson(calendarId: _id.text.trim()),
      );
      error = switch (response) {
        Response(isSuccessful: true) => null,
        // 長すぎる ID などの検証の 400 は、本文が GroupCalendar ではない
        Response(statusCode: 400) when _unreadable(response) =>
          'サービスアカウントに共有されていません。',
        _ => '保存できませんでした。',
      };
    } catch (_) {
      error = '保存できませんでした。';
    }
    if (error == null) container.invalidate(groupCalendarsProvider(groupId));
    // 離れ始めた画面もしばらく mounted のままなので、mounted では見分けない
    if (!mounted ||
        !(ModalRoute.of(context)?.isCurrent ?? false) ||
        isLeavingToParent(context)) {
      if (error != null) messenger.showSnackBar(SnackBar(content: Text(error)));
      return;
    }

    if (error == null) {
      _back(groupId);
      return;
    }
    setState(() {
      _submitting = false;
      _error = error;
    });
  }

  bool _unreadable(Response<GroupCalendar> response) {
    try {
      final body = jsonDecode(response.bodyString);
      return body is Map<String, dynamic> &&
          GroupCalendar.fromJson(body).readable == false;
    } on Object {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final groupId = ref.watch(currentGroupIdProvider);
    final calendars = ref.watch(groupCalendarsProvider(groupId));
    final saved = calendars.value;
    if (saved != null && !_filled) {
      _id.text = widget.kind.of(saved).calendarId;
      _filled = true;
    }
    final canSubmit =
        saved != null &&
        !_submitting &&
        _id.text.trim().isNotEmpty &&
        _id.text.trim() != widget.kind.of(saved).calendarId;

    return SubpageScaffold(
      onBack: () => _back(groupId),
      child: PageBody(
        title: '${widget.kind.label}のカレンダー',
        description: widget.kind.use,
        children: [
          if (calendars case AsyncValue(hasError: true, hasValue: false))
            const NoticeText('カレンダーの設定を読み込めませんでした。')
          else ...[
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                const Text(
                  'Google カレンダーの設定の「特定のユーザーまたはグループと共有する」に、次のサービスアカウントを追加してください。',
                ),
                ReaderAccount(email: saved?.readerEmail),
              ],
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 16,
              children: [
                const Text(
                  '共有したカレンダーの ID を入力してください。カレンダー ID は、Google カレンダーの設定の「カレンダーの統合」にあります。',
                ),
                TextField(
                  controller: _id,
                  enabled: saved != null && !_submitting,
                  autofocus: true,
                  onChanged: (_) => setState(() => _error = null),
                  onSubmitted: (_) => canSubmit ? _submit(groupId) : null,
                  decoration: InputDecoration(
                    labelText: 'カレンダー ID',
                    errorText: _error,
                  ),
                ),
                FilledButton(
                  onPressed: canSubmit ? () => _submit(groupId) : null,
                  child: const Text('保存'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
