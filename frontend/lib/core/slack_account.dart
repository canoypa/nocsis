import 'package:nocsis/generated/api_client/api.models.swagger.dart';

/// Slack のメンバー ID の形。ワークスペースの人は U、Enterprise Grid の人は W で始まる
bool isSlackUserId(String value) =>
    RegExp(r'^[UW][A-Z0-9]{1,31}$').hasMatch(value);

/// Slack がメンションに出すとおりの名前。名前が無ければメンバー ID
String slackHandle(SlackMember member) =>
    member.displayName.isEmpty ? member.slackUserId : '@${member.displayName}';

/// 入れた文字から決まる Slack の人
sealed class SlackAccountInput {}

/// 1人に決まった
class SlackAccountFound extends SlackAccountInput {
  final String slackUserId;
  SlackAccountFound(this.slackUserId);
}

/// 同じ表示名の人が複数いて、決まらない
class SlackAccountAmbiguous extends SlackAccountInput {}

/// 当たる人がいない
class SlackAccountNotFound extends SlackAccountInput {}

/// 入れた文字を、@表示名かメンバー ID として読む。[withoutAt] なら、先頭の @ を省いた表示名も読む。
/// 「UMEDA」のように表示名がメンバー ID の形に見えることもあるので、表示名を先に探し、
/// 誰にも当たらないときだけ ID として受け取る (一覧にない人や、一覧を読めないときの ID も通す)
SlackAccountInput resolveSlackAccount(
  List<SlackMember> members,
  String input, {
  bool withoutAt = false,
}) {
  final value = input.trim();
  final handle = withoutAt && !value.startsWith('@') ? '@$value' : value;
  final found = [
    for (final member in members)
      if (slackHandle(member) == handle || slackHandle(member) == value)
        member.slackUserId,
  ];
  return switch (found) {
    [final id] => SlackAccountFound(id),
    [_, _, ...] => SlackAccountAmbiguous(),
    [] when isSlackUserId(value) => SlackAccountFound(value),
    [] => SlackAccountNotFound(),
  };
}
