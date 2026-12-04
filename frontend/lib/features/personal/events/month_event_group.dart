import 'package:nocsis/generated/api_client/api.models.swagger.dart';

// 月毎のイベントグループ
class MonthEventGroup {
  final String month;
  final List<Event> items;

  MonthEventGroup({required this.month, required this.items});
}
