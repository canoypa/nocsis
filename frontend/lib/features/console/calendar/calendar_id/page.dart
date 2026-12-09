import 'dart:convert';

import 'package:chopper/chopper.dart' show Response;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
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

  Future<void> _submit(String groupId, GroupCalendars saved) async {
    setState(() {
      _submitting = true;
      _error = null;
    });
    final id = _id.text.trim();

    Response<GroupCalendars>? response;
    try {
      final client = await ref.read(apiClientProvider.future);
      response = await client.apiV1GroupsGroupIdCalendarsPut(
        groupId: groupId,
        body: GroupCalendarsPutJson(
          classesCalendarId: widget.kind == CalendarKind.classes
              ? id
              : saved.classes.calendarId,
          eventsCalendarId: widget.kind == CalendarKind.events
              ? id
              : saved.events.calendarId,
        ),
      );
    } catch (_) {
      response = null;
    }
    if (!mounted) return;

    if (response != null && response.isSuccessful) {
      ref.invalidate(groupCalendarsProvider(groupId));
      _back(groupId);
      return;
    }
    final readable = response?.statusCode == 400
        ? widget.kind
              .of(
                GroupCalendars.fromJson(
                  jsonDecode(response!.bodyString) as Map<String, dynamic>,
                ),
              )
              .readable
        : null;
    setState(() {
      _submitting = false;
      _error = readable == false ? 'サービスアカウントに共有されていません。' : '保存できませんでした。';
    });
  }

  @override
  Widget build(BuildContext context) {
    final groupId = ref.watch(currentGroupIdProvider);
    final saved = ref.watch(groupCalendarsProvider(groupId)).value;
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
                onSubmitted: (_) => canSubmit ? _submit(groupId, saved) : null,
                decoration: InputDecoration(
                  labelText: 'カレンダー ID',
                  errorText: _error,
                ),
              ),
              FilledButton(
                onPressed: canSubmit ? () => _submit(groupId, saved) : null,
                child: const Text('保存'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
