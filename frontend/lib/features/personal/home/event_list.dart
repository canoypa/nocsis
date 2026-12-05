import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:nocsis/features/personal/schedule_list.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/core/event_date.dart';

class EventListView extends StatelessWidget {
  final List<Event> items;

  const EventListView({super.key, required this.items});

  @override
  Widget build(BuildContext context) {
    return ScheduleList(
      heading: const Text('イベント'),
      children: [
        for (final data in items)
          ListTile(
            title: Text(data.title),
            subtitle: Text(DateFormat('M月d日').format(data.startDate)),
          ),
      ],
    );
  }
}
