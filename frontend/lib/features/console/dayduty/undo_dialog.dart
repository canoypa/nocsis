import 'package:material_ui/material_ui.dart';
import 'package:nocsis/features/console/dayduty/change_dialog.dart';
import 'package:nocsis/features/console/dayduty/schedule_provider.dart';

/// その日に加えた最後の変更を取り消す確認
class UndoChangeDialog extends StatelessWidget {
  final String groupId;
  final DateTime date;
  final String recordId;

  /// 取り消したときの日直の名前
  final String previousNames;

  const UndoChangeDialog({
    super.key,
    required this.groupId,
    required this.date,
    required this.recordId,
    required this.previousNames,
  });

  @override
  Widget build(BuildContext context) {
    return DaydutyChangeDialog(
      groupId: groupId,
      title: '変更を取り消す',
      description: '${monthDay(date)}の日直を $previousNames に戻します。',
      confirmLabel: '取り消す',
      change: (client) async {
        final response = await client
            .apiV1GroupsGroupIdDaydutyRecordsRecordIdDelete(
              groupId: groupId,
              recordId: recordId,
            );
        return response.isSuccessful;
      },
    );
  }
}
