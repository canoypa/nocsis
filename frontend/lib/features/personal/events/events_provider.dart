import 'package:nocsis/core/unexpected_failure.dart';
import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:nocsis/core/event_date.dart';
import 'package:nocsis/features/personal/events/month_event_group.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/providers/api_client.dart';

final eventsProvider = FutureProvider.autoDispose
    .family<List<MonthEventGroup>, String>((ref, groupId) async {
      final DateTime now = DateTime.now();
      final DateTime today = DateTime(now.year, now.month, now.day);

      final client = await ref.read(apiClientProvider.future);

      final response = await client.apiV1GroupsGroupIdEventsGet(
        groupId: groupId,
        from: today,
        limit: 3,
      );

      if (response.isSuccessful && response.body != null) {
        final events = response.body!.items;

        // 月毎にグループ化
        final monthGroups = groupBy(events, (Event event) {
          return DateFormat('yyyy-MM').format(event.startDate);
        });

        // MonthEventGroupのリストに変換
        final result = monthGroups.entries.map((entry) {
          final date = DateTime.parse('${entry.key}-01');
          final monthName = DateFormat('yyyy-MM').format(date);
          return MonthEventGroup(month: monthName, items: entry.value);
        }).toList();

        // 日付順にソート
        result.sort((a, b) => a.month.compareTo(b.month));

        return result;
      } else {
        throw UnexpectedResponse(response);
      }
    });
