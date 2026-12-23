import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'undo_problem_provider.g.dart';

/// SnackBar の「取り消す」が通らなかったか。SnackBar とシートはもう閉じているので、失敗は日直の画面の見出しの直下に出す。
/// SnackBar はほかの画面でも押せるので、日直の画面で見せるまで残し、見せた後に離れたら消す
@riverpod
class DaydutyUndoProblem extends _$DaydutyUndoProblem {
  /// 見せるまで残すのをやめる
  void Function()? _release;

  @override
  bool build(String groupId) {
    ref.onCancel(() => _release?.call());
    return false;
  }

  void show() {
    _release = ref.keepAlive().close;
    state = true;
  }

  void clear() => state = false;
}
