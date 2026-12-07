import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:nocsis/components/panes.dart';
import 'package:nocsis/features/personal/home/day_schedule.dart';
import 'package:nocsis/features/personal/home/toggle_day.dart';
import 'package:nocsis/providers/current_group_id.dart';
import 'package:riverpod_annotation/experimental/scope.dart';

@Dependencies([currentGroupId])
class MainView extends StatefulWidget {
  const MainView({super.key});

  @override
  State<StatefulWidget> createState() {
    return _MainViewState();
  }
}

class _MainViewState extends State<MainView> {
  late PageController controller;

  late int _epochDay;

  Duration zoneDiff = const Duration(hours: 9);

  _MainViewState() {
    // 日本時間のエポック日を取得するため +9 時間
    final nowEpoch = DateTime.now().add(zoneDiff).millisecondsSinceEpoch;

    _epochDay = (nowEpoch / Duration.millisecondsPerDay).floor();

    controller = PageController(initialPage: _epochDay);
  }

  DateTime _parseEpochDay(int epochDay) {
    final int epoch = epochDay * Duration.millisecondsPerDay;

    return DateTime.fromMillisecondsSinceEpoch(epoch, isUtc: true);
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          alignment: Alignment.topCenter,
          padding: EdgeInsets.only(top: paneContentPadding(context).top),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 800),
            child: ToggleDay(
              label: DateFormat(
                "M月d日 (E)",
                "ja_JP",
              ).format(_parseEpochDay(_epochDay)),
              onClickLeft: () {
                controller.previousPage(
                  duration: const Duration(milliseconds: 300),
                  curve: Curves.easeOutCubic,
                );
              },
              onClickRight: () {
                controller.nextPage(
                  duration: const Duration(milliseconds: 300),
                  curve: Curves.easeOutCubic,
                );
              },
            ),
          ),
        ),
        Expanded(
          child: PageView.builder(
            controller: controller,
            itemBuilder: (context, index) {
              // スワイプ範囲は表示範囲全体にするため、子要素のみサイズ制限
              return LayoutBuilder(
                builder: (context, constraints) {
                  return SingleChildScrollView(
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: 800,
                          minHeight: constraints.maxHeight,
                        ),
                        child: DaySchedule(epochDay: index),
                      ),
                    ),
                  );
                },
              );
            },
            onPageChanged: (value) {
              setState(() {
                _epochDay = value;
              });
            },
          ),
        ),
      ],
    );
  }
}
