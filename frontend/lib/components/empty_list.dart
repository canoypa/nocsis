import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/notice_text.dart';
import 'package:nocsis/components/segmented_list.dart';

/// 項目が1つもない一覧。一覧の項目と同じ形の中に知らせを出す
class EmptyList extends StatelessWidget {
  final String text;

  const EmptyList(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    return SegmentedList(children: [ListTile(title: NoticeText(text))]);
  }
}
