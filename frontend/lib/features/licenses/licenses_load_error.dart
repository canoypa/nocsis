import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/notice_text.dart';
import 'package:nocsis/components/problem_notice.dart';

/// ライセンスを読み込めなかったことを出す
class LicensesLoadError extends StatelessWidget {
  final EdgeInsets padding;

  const LicensesLoadError({super.key, required this.padding});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: const NoticeText(unexpectedProblemMessage),
    );
  }
}
