import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:nocsis/features/personal/schedule_list.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';

class ClassListView extends StatelessWidget {
  final List<Class> items;

  const ClassListView({super.key, required this.items});

  @override
  Widget build(BuildContext context) {
    return ScheduleList(
      heading: const Text('授業'),
      children: [
        for (final data in items)
          ListTile(
            title: Text(data.title),
            subtitle: Row(
              spacing: 8,
              children: [
                Text('${data.period}限目'),
                Text('${_time(data.startAt)}-${_time(data.endAt)}'),
              ],
            ),
          ),
      ],
    );
  }
}

String _time(DateTime at) => DateFormat('HH:mm').format(at.toLocal());
