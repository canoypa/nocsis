import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'teacher_delete_selection_provider.g.dart';

/// 削除のモードで選んでいる先生の ID。null なら削除のモードではない。
/// 生徒の選択 (MemberDeleteSelection) とは別に持ち、生徒と先生を一緒には消さない
@riverpod
class TeacherDeleteSelection extends _$TeacherDeleteSelection {
  @override
  Set<String>? build(String groupId) => null;

  void start() => state = {};

  void cancel() => state = null;

  void toggle(String teacherId) {
    final current = state;
    if (current == null) return;
    state = current.contains(teacherId)
        ? ({...current}..remove(teacherId))
        : {...current, teacherId};
  }

  void selectAll(Iterable<String> teacherIds) => state = {...teacherIds};
}
