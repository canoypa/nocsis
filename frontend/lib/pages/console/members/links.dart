import 'package:nocsis/pages/console/members/link_column.dart';
import 'package:nocsis/pages/console/slack/member_link.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'links.g.dart';

/// メンバーの画面に差し込む、外のアカウントとの結びつけ。連携しているものだけを集める
@riverpod
List<MemberLink> memberLinks(Ref ref, String groupId) => [
  ?ref.watch(slackMemberLinkProvider(groupId)),
];
