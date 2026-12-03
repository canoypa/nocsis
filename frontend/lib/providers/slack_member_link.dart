import 'package:nocsis/core/member_link.dart';
import 'package:nocsis/components/slack_account_field.dart';
import 'package:nocsis/components/slack_account.dart';
import 'package:nocsis/providers/slack.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'slack_member_link.g.dart';

/// メンバーの画面に差し込む Slack アカウント。連携していないグループには出さない (null)
@riverpod
MemberLink? slackMemberLink(Ref ref, String groupId) {
  final slackMembers = ref.watch(slackMembersProvider(groupId));
  // 結びつけはセルが読むが、セルはメンバーの一覧が返ってから描かれる。
  // 画面を開いた時点で読み始め、メンバーと Slack の一覧と並べて取る
  ref.listen(slackLinksProvider(groupId), (_, _) {});
  // 連携しているかは、一覧を読めて初めて分かる。
  // 読めなかったときは連携していないとは限らないので、一覧を読めないトークンと同じく ID だけで扱う
  if (slackMembers.hasValue && slackMembers.value == null) return null;
  if (!slackMembers.hasValue && !slackMembers.hasError) return null;

  return MemberLink(
    heading: 'Slack アカウント',
    cell: (context, member) =>
        SlackAccountCell(groupId: groupId, member: member),
    field: (context, member, onChanged) => SlackAccountField(
      groupId: groupId,
      member: member,
      onChanged: onChanged,
    ),
  );
}
