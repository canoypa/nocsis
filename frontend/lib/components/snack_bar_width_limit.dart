import 'package:material_ui/material_ui.dart';

/// M3 に上限の数値はないので、Jetpack Compose の M3 の Snackbar の最大幅に合わせる
const _maxWidth = 600.0;

/// Flutter の既定の insetPadding の左右。これを残せない幅では、既定どおり左右を空けて横いっぱいに出す
const _defaultSideInset = 15.0;

/// 中で出す floating の SnackBar の幅を [_maxWidth] までにし、画面の中央にそろえる
///
/// SnackBar を出すのはいちばん外側の Scaffold なので、画面の幅で決める
class SnackBarWidthLimit extends StatelessWidget {
  final Widget child;

  const SnackBarWidthLimit({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final theme = Theme.of(context);
        // 余白で幅を決めると窓の幅が変わるたびにテーマが変わり、テーマを読むものがすべて作り直されるので、変わるのが境目だけの width で決める
        final wide = constraints.maxWidth - _defaultSideInset * 2 >= _maxWidth;

        return Theme(
          data: theme.copyWith(
            snackBarTheme: theme.snackBarTheme.copyWith(
              width: wide ? _maxWidth : null,
            ),
          ),
          child: child,
        );
      },
    );
  }
}
