import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'undo_problem_provider.g.dart';

/// SnackBar の「取り消す」が通らなかったか。SnackBar とシートはもう閉じているので、失敗は日直の画面の見出しの直下に出す
@riverpod
class DaydutyUndoProblem extends _$DaydutyUndoProblem {
  @override
  bool build(String groupId) => false;

  void show() => state = true;

  void clear() => state = false;
}
