import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'members.g.dart';

@riverpod
Future<List<Member>> members(Ref ref, String groupId) async {
  final client = await ref.watch(apiClientProvider.future);
  final response = await client.apiV1GroupsGroupIdMembersGet(groupId: groupId);

  if (response.isSuccessful && response.body != null) {
    return response.body!.items;
  } else {
    throw Exception('Members fetch failed: ${response.statusCode}');
  }
}

/// 選んだ ID のうち、今の一覧にいる生徒。選んだ後に一覧を読み直して、いなくなった人は数えず送らない
List<Member> selectedMembers(List<Member> members, Set<String> selection) => [
  for (final member in members)
    if (selection.contains(member.id)) member,
];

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
