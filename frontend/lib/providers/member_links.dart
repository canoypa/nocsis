import 'package:nocsis/components/member_link.dart';
import 'package:nocsis/providers/slack_member_link.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'member_links.g.dart';

/// メンバーの画面に差し込む、外のアカウントとの結びつけ。連携しているものだけを集める
@riverpod
List<MemberLink> memberLinks(Ref ref, String groupId) => [
  ?ref.watch(slackMemberLinkProvider(groupId)),
];
