import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/page_body.dart';

class ConsoleDayDutyPage extends StatelessWidget {
  const ConsoleDayDutyPage({super.key});

  @override
  Widget build(BuildContext context) {
    return PageBody(
      title: '日直',
      description: '日直の確認や周期の設定を行えます。',
      children: [
        PageSection(
          title: '開始日の設定',
          children: [
            const Text(
              '出席番号1番の人が日直になる日付を入力してください。この日が基準になり、翌日は出席番号2番の人が日直になります。',
            ),
            TextField(
              controller: TextEditingController(text: 'WIP'),
              enabled: false,
              decoration: const InputDecoration(
                constraints: BoxConstraints(maxWidth: 800),
                border: OutlineInputBorder(),
                labelText: '開始日',
              ),
            ),
          ],
        ),
      ],
    );
  }
}
