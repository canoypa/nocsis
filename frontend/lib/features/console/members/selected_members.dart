import 'package:nocsis/generated/api_client/api.models.swagger.dart';

/// 選んだ ID のうち、今の一覧にいる生徒。選んだ後に一覧を読み直して、いなくなった人は数えず送らない
List<Member> selectedMembers(List<Member> members, Set<String> selection) => [
  for (final member in members)
    if (selection.contains(member.id)) member,
];
