import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/problem_notice.dart';

/// 読み込みに失敗したときに、中身の代わりに出す。読み直しは何度しても同じ結果なので、その場でやり直せるようにする
class LoadFailure extends StatelessWidget {
  /// 読み直している間は null にして、押せなくする
  final VoidCallback? onReload;

  const LoadFailure({super.key, required this.onReload});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        const ProblemNotice(),
        TextButton(onPressed: onReload, child: const Text('再読み込み')),
      ],
    );
  }
}
