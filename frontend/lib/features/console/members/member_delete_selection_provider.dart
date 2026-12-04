import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'member_delete_selection_provider.g.dart';

/// 削除のモードで選んでいる生徒の ID。null なら削除のモードではない。
/// 確かめるダイアログはルートで開くので、画面との間で選んだものをここで受け渡す。
/// 画面を離れると捨てる (ダイアログを開いている間も、下に画面が残っている)
@riverpod
class MemberDeleteSelection extends _$MemberDeleteSelection {
  @override
  Set<String>? build(String groupId) => null;

  void start() => state = {};

  void cancel() => state = null;

  void toggle(String memberId) {
    final current = state;
    if (current == null) return;
    state = current.contains(memberId)
        ? ({...current}..remove(memberId))
        : {...current, memberId};
  }

  void selectAll(Iterable<String> memberIds) => state = {...memberIds};
}
