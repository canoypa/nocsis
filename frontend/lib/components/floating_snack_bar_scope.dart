import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// M3 に上限の数値はないので、Jetpack Compose の M3 の Snackbar の最大幅に合わせる
const _maxWidth = 600.0;

/// Flutter の M3 の既定の insetPadding。狭い置き場では、これだけ空けて横いっぱいに出す
const _defaultInsetPadding = EdgeInsets.fromLTRB(15, 5, 15, 10);

/// 中で出した SnackBar を浮かせ (floating)、幅を [_maxWidth] までにして置き場の中央にそろえる
class FloatingSnackBarScope extends StatelessWidget {
  final Widget child;

  const FloatingSnackBarScope({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final theme = Theme.of(context);
        // SnackBarThemeData.width は、ボタンなどがテーマを補間する途中で behavior と食い違って assert に落ちるので、左右の余白で幅を決める
        final side = math.max(
          _defaultInsetPadding.left,
          (constraints.maxWidth - _maxWidth) / 2,
        );

        return Theme(
          data: theme.copyWith(
            snackBarTheme: theme.snackBarTheme.copyWith(
              behavior: SnackBarBehavior.floating,
              insetPadding: _defaultInsetPadding.copyWith(
                left: side,
                right: side,
              ),
            ),
          ),
          child: child,
        );
      },
    );
  }
}
