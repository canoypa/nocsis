import 'package:material_ui/material_ui.dart';
import 'package:nocsis/features/console/dayduty/change_dialog.dart';
import 'package:nocsis/features/console/dayduty/schedule_provider.dart';
import 'package:nocsis/generated/api_client/api.swagger.dart';

/// その日の日直の、今回の番を飛ばす確認
class SkipDialog extends StatelessWidget {
  final String groupId;
  final DateTime date;
  final String memberId;
  final String memberName;

  /// 飛ばしたときの次の番の日。1年より先なら null
  final DateTime? nextDate;

  const SkipDialog({
    super.key,
    required this.groupId,
    required this.date,
    required this.memberId,
    required this.memberName,
    required this.nextDate,
  });

  @override
  Widget build(BuildContext context) {
    final next = nextDate;
    return DaydutyChangeDialog(
      groupId: groupId,
      title: '今回の番を飛ばす',
      description: next == null
          ? '$memberName の今回の番を飛ばします。'
          : '$memberName の今回の番を飛ばします。次の番は ${monthDay(next)} です。',
      confirmLabel: '飛ばす',
      change: (client) async {
        final response = await client.apiV1GroupsGroupIdDaydutyRecordsPost(
          groupId: groupId,
          body: ApiV1GroupsGroupIdDaydutyRecordsPost$RequestBody(
            kind: 'skip',
            date: date,
            member: memberId,
          ),
        );
        return response.isSuccessful;
      },
    );
  }
}
