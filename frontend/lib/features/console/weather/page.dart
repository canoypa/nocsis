import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/page_body.dart';

class ConsoleWeatherPage extends StatelessWidget {
  const ConsoleWeatherPage({super.key});

  @override
  Widget build(BuildContext context) {
    return PageBody(
      title: '気象データ連携',
      description: '気象データの取得に関する設定を行えます。',
      children: [
        PageSection(
          title: '気象データを取得する地点',
          children: [
            const Text('天気/降水確率データを取得する地点の緯度経度を入力してください。'),
            TextField(
              controller: TextEditingController(text: 'WIP'),
              enabled: false,
              decoration: const InputDecoration(
                constraints: BoxConstraints(maxWidth: 800),
                border: OutlineInputBorder(),
                labelText: '緯度',
              ),
            ),
            TextField(
              controller: TextEditingController(text: 'WIP'),
              enabled: false,
              decoration: const InputDecoration(
                constraints: BoxConstraints(maxWidth: 800),
                border: OutlineInputBorder(),
                labelText: '経度',
              ),
            ),
          ],
        ),
      ],
    );
  }
}
