import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// 入力欄と関係ない、予期しない失敗の文。原因も何の操作かも言わない。
/// 原因は見分けられず、何をしていたかは利用者が分かっている
const unexpectedProblemMessage = '問題が発生しました。';

/// 入力欄と関係ない失敗の知らせ。画面やダイアログの見出しの直下か、失敗した物事の節の説明の下に置く。
/// 箱で囲まず、入力欄のエラーと同じアイコンとエラーの色の文で示す
class ProblemNotice extends StatefulWidget {
  /// サーバーが理由を返し、利用者が直せるときは、その理由と直し方
  final String message;

  final FocusNode? focusNode;

  /// 出たときにフォーカスを移し、見えるところまでスクロールする
  final bool autofocus;

  const ProblemNotice({
    super.key,
    this.message = unexpectedProblemMessage,
    this.focusNode,
    this.autofocus = false,
  });

  @override
  State<ProblemNotice> createState() => _ProblemNoticeState();
}

class _ProblemNoticeState extends State<ProblemNotice> {
  FocusNode? _ownFocus;
  FocusNode get _focus => widget.focusNode ?? (_ownFocus ??= FocusNode());

  @override
  void initState() {
    super.initState();
    if (!widget.autofocus) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _focus.requestFocus();
      Scrollable.ensureVisible(
        context,
        duration: Durations.medium2,
        curve: Easing.standard,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      );
    });
  }

  @override
  void dispose() {
    _ownFocus?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.error;
    return Focus(
      focusNode: _focus,
      child: Semantics(
        liveRegion: true,
        child: Row(
          spacing: 8,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Symbols.error, color: color, size: 20),
            Expanded(
              child: Text(
                widget.message,
                style: theme.textTheme.bodyMedium?.copyWith(color: color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
