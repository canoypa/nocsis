import 'package:material_ui/material_ui.dart';
import 'package:nocsis/features/classroom/clock.dart';
import 'package:nocsis/features/classroom/daydudy.dart';
import 'package:nocsis/features/classroom/weather_info.dart';
import 'package:nocsis/providers/current_group_id.dart';
import 'package:riverpod_annotation/experimental/scope.dart';

@Dependencies([currentGroupId])
class HomeInfo extends StatelessWidget {
  const HomeInfo({super.key});

  @override
  Widget build(BuildContext context) {
    return const Stack(
      children: [
        Align(alignment: Alignment.topLeft, child: WeatherInfo()),
        Align(
          alignment: Alignment.bottomLeft,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [Daydudy(), Clock()],
          ),
        ),
      ],
    );
  }
}
