import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/notice_text.dart';

/// 項目が1つもない一覧。一覧と同じ枠の中に知らせを出す
class EmptyList extends StatelessWidget {
  final String text;

  const EmptyList(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    return Card.outlined(
      margin: EdgeInsets.zero,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(24),
        child: NoticeText(text),
      ),
    );
  }
}
