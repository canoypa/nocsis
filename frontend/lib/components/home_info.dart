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
                // 名前と時計のあいだに点の行を足すと、2人以上の日だけ名前が上がるか、1人の日にも空きをとることになる。
                // 時計の枠は数字の上が空いているので、点はそこに重ねている。
                Stack(
                  children: [
                    const Clock(),
                    PositionedDirectional(
                      top: 0,
                      start: iconSize + DaydudyName.iconGap,
                      end: 0,
                      child: const DaydudyDots(),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
