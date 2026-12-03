import 'package:nocsis/generated/api_client/api.models.swagger.dart';

/// Slack がメンションに出すとおりの名前。名前が無ければメンバー ID
String slackHandle(SlackMember member) =>
    member.displayName.isEmpty ? member.slackUserId : '@${member.displayName}';
