import 'package:material_ui/material_ui.dart';
import 'package:nocsis/core/window_size_class.dart';

/// M3 では、狭い幅で入力欄のあるダイアログは全画面にする
bool isCompactDialog(BuildContext context) => context.windowSizeClass < .medium;

const compactDialogPadding = EdgeInsets.fromLTRB(16, 8, 16, 24);

/// 変更のフォームの見出しと面。全画面のときは面を付けない。
/// 幅が変わっても入力中の欄を作り直さないよう、どちらの幅でも同じ形に組む
class DialogForm extends StatelessWidget {
  final String title;
  final List<Widget> children;

  const DialogForm({super.key, required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final compact = isCompactDialog(context);

    return Container(
      decoration: dialogSurface(context, compact: compact),
      width: compact ? double.infinity : null,
      constraints: const BoxConstraints(maxWidth: 800),
      child: SingleChildScrollView(
        padding: compact ? compactDialogPadding : const EdgeInsets.all(64),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Align(
              alignment: compact ? Alignment.centerLeft : Alignment.center,
              child: Text(
                title,
                style: compact
                    ? textTheme.headlineSmall
                    : textTheme.displaySmall,
              ),
            ),
            SizedBox(height: compact ? 24 : 48),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// 全画面のときも DecoratedBox を残し、幅が変わったときに中身を作り直させない
BoxDecoration dialogSurface(BuildContext context, {required bool compact}) =>
    BoxDecoration(
      borderRadius: BorderRadius.circular(28),
      color: compact
          ? null
          : Theme.of(context).colorScheme.surfaceContainerHigh,
    );
