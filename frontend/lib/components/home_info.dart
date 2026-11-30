import 'package:material_ui/material_ui.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:nocsis/components/clock.dart';
import 'package:nocsis/components/daydudy.dart';
import 'package:nocsis/components/daydudy_rotation.dart';
import 'package:nocsis/components/weather_info.dart';
import 'package:nocsis/providers/current_group_id.dart';
import 'package:riverpod_annotation/experimental/scope.dart';

@Dependencies([currentGroupId])
class HomeInfo extends StatelessWidget {
  const HomeInfo({super.key});

  @override
  Widget build(BuildContext context) {
    final iconSize = 48.sp;
    return Stack(
      children: [
        const Align(alignment: Alignment.topLeft, child: WeatherInfo()),
        Align(
          alignment: Alignment.bottomLeft,
          child: Daydudy(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DaydudyName(iconSize: iconSize),
                Padding(
                  padding: EdgeInsetsDirectional.only(
                    start: iconSize + DaydudyName.iconGap,
                  ),
                  child: const DaydudyDots(),
                ),
                const Clock(),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
