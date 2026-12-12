import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// 欄と関係ない、予期しない失敗の文。原因は見分けられないので言わない。どの画面でも同じ
const unexpectedProblemMessage = '問題が発生しました。';

/// 欄と関係ない失敗の知らせ。面の見出しの直下に置く
class ProblemNotice extends StatelessWidget {
  final FocusNode? focusNode;

  const ProblemNotice({super.key, this.focusNode});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Focus(
      focusNode: focusNode,
      child: Semantics(
        liveRegion: true,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: colorScheme.errorContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            spacing: 12,
            children: [
              Icon(Symbols.error, color: colorScheme.onErrorContainer),
              Expanded(
                child: Text(
                  unexpectedProblemMessage,
                  style: TextStyle(color: colorScheme.onErrorContainer),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
