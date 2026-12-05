import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/page_body.dart';

class ConsoleSlackPage extends StatelessWidget {
  const ConsoleSlackPage({super.key});

  @override
  Widget build(BuildContext context) {
    return PageBody(
      title: 'Slack 連携',
      description: 'Slack への各種通知メッセージの送信を管理します。',
      children: [
        PageSection(
          title: 'トークン',
          children: [
            TextField(
              controller: TextEditingController(text: 'WIP'),
              enabled: false,
              decoration: const InputDecoration(
                constraints: BoxConstraints(maxWidth: 800),
                border: OutlineInputBorder(),
                labelText: 'トークン',
              ),
            ),
          ],
        ),
        PageSection(
          title: 'イベント通知',
          children: [
            const Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('イベント通知を受け取る'),
                Switch(value: true, onChanged: null),
              ],
            ),
            TextField(
              controller: TextEditingController(text: 'WIP'),
              enabled: false,
              decoration: const InputDecoration(
                constraints: BoxConstraints(maxWidth: 800),
                border: OutlineInputBorder(),
                labelText: '通知時刻',
              ),
            ),
            TextField(
              controller: TextEditingController(text: 'WIP'),
              enabled: false,
              decoration: const InputDecoration(
                constraints: BoxConstraints(maxWidth: 800),
                border: OutlineInputBorder(),
                labelText: '通知するチャンネル',
              ),
            ),
          ],
        ),
        PageSection(
          title: '日直通知',
          children: [
            const Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('日直通知を受け取る'),
                Switch(value: true, onChanged: null),
              ],
            ),
            TextField(
              controller: TextEditingController(text: 'WIP'),
              enabled: false,
              decoration: const InputDecoration(
                constraints: BoxConstraints(maxWidth: 800),
                border: OutlineInputBorder(),
                labelText: '通知時刻',
              ),
            ),
            TextField(
              controller: TextEditingController(text: 'WIP'),
              enabled: false,
              decoration: const InputDecoration(
                constraints: BoxConstraints(maxWidth: 800),
                border: OutlineInputBorder(),
                labelText: '通知するチャンネル',
              ),
            ),
          ],
        ),
      ],
    );
  }
}
