import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/page_body.dart';

class ConsoleCalendarPage extends StatelessWidget {
  const ConsoleCalendarPage({super.key});

  @override
  Widget build(BuildContext context) {
    return PageBody(
      title: 'カレンダー',
      description: '授業とイベントを管理します。',
      children: [
        PageSection(
          title: 'Google カレンダーへのアクセス設定',
          children: [
            const Text(
              'Nocsis がカレンダーにアクセスして授業/イベントを取得できるようにするために、以下のサービスアカウントを対象の Google カレンダーに追加してください。',
            ),
            TextField(
              controller: TextEditingController(text: 'WIP'),
              enabled: false,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                labelText: 'サービスアカウント',
              ),
            ),
          ],
        ),
        PageSection(
          title: '授業',
          children: [
            const Text('授業を管理している Google カレンダーの ID を入力してください。'),
            TextField(
              controller: TextEditingController(text: 'WIP'),
              enabled: false,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                labelText: 'カレンダー ID',
              ),
            ),
          ],
        ),
        PageSection(
          title: 'イベント',
          children: [
            const Text('イベントを管理している Google カレンダーの ID を入力してください。'),
            TextField(
              controller: TextEditingController(text: 'WIP'),
              enabled: false,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                labelText: 'カレンダー ID',
              ),
            ),
          ],
        ),
      ],
    );
  }
}
