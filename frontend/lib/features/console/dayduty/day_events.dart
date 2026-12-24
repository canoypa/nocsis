import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/generated/api_client/api.enums.swagger.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';

typedef DayEvent = DaydutySchedule$Rows$Item$Days$Item$Events$Item;
typedef DayEventKind = DaydutySchedule$Rows$Item$Days$Item$Events$ItemKind;

/// その日に起きたことの言い方。記録なので体言止めにする。シートの行と一覧の帯で同じ言葉を使う。
/// 日直のない日 [noDutyLabel] は、決まりの名前か、名前がなければ繰り返しの中身
String dayEventText(DayEvent event, {String? noDutyLabel}) {
  final names = event.members.map((m) => m.name).toList();
  final name = names.firstOrNull ?? '';
  return switch (event.kind) {
    DayEventKind.add => '日直を追加',
    DayEventKind.skip => '$nameをスキップ',
    DayEventKind.swap => '${names.join('と')}の順番を入れ替え',
    DayEventKind.unavailable => '$nameの日直をしない日${_named(event.rule?.summary)}',
    DayEventKind.noDuty => '日直のない日${_named(noDutyLabel)}',
    DayEventKind.swaggerGeneratedUnknown => '',
  };
}

String _named(String? name) => name == null ? '' : '（$name）';

/// 日直のない日の理由になる決まりの名前。名前がなければ null
String? noDutyReason(List<DayEvent> events) => events
    .where((e) => e.kind == DayEventKind.noDuty)
    .firstOrNull
    ?.rule
    ?.summary;

/// 日直のない日の帯に出す言葉
String noDutyText(List<DayEvent> events) =>
    '日直なし${_named(noDutyReason(events))}';

/// それを受けて番が回った人。回る人がいなければ null
String? dayEventResultText(DayEvent event) => switch (event.result) {
  final result? => '${result.name}に変更',
  null => null,
};

/// 一覧の帯に出す、その日の変更。日直のない日の決まりは変更ではないので数えない。何も無ければ null
String? dayChangesText(List<DayEvent> events) {
  final changes = events.where((e) => e.kind != DayEventKind.noDuty).toList();
  if (changes.isEmpty) return null;
  final first = dayEventText(changes.first);
  return changes.length == 1 ? first : '$first、ほか${changes.length - 1}件';
}

IconData dayEventIcon(DayEventKind kind) => switch (kind) {
  DayEventKind.add => Symbols.add,
  DayEventKind.skip => Symbols.redo,
  DayEventKind.swap => Symbols.swap_horiz,
  DayEventKind.unavailable => Symbols.perm_contact_calendar,
  DayEventKind.noDuty => Symbols.calendar_today,
  DayEventKind.swaggerGeneratedUnknown => Symbols.circle,
};
