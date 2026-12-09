import 'package:nocsis/generated/api_client/api.swagger.dart';

/// グループが読むカレンダーの種類
enum CalendarKind {
  classes(label: '授業', use: 'その日の時間割を、教室の画面とホームに表示します。'),
  events(label: 'イベント', use: '行事などの予定を、教室の画面とホームに表示し、Slack で知らせます。');

  final String label;

  /// 共有すると何ができるか
  final String use;

  const CalendarKind({required this.label, required this.use});

  GroupCalendar of(GroupCalendars calendars) => switch (this) {
    classes => calendars.classes,
    events => calendars.events,
  };
}
