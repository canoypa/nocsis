import 'package:flutter_test/flutter_test.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/features/console/members/slack_account.dart';

void main() {
  const members = [
    SlackMember(slackUserId: 'U1', displayName: 'UMEDA', realName: '梅田'),
    SlackMember(slackUserId: 'U2', displayName: 'たなか', realName: '田中 一'),
    SlackMember(slackUserId: 'U3', displayName: 'たなか', realName: '田中 二'),
  ];

  String? idOf(String input, {bool withoutAt = false}) =>
      switch (resolveSlackAccount(members, input, withoutAt: withoutAt)) {
        SlackAccountFound(:final slackUserId) => slackUserId,
        _ => null,
      };

  test('メンバー ID の形に見える表示名は、ID より表示名として読む', () {
    expect(idOf('@UMEDA'), 'U1');
    expect(idOf('UMEDA', withoutAt: true), 'U1');
  });

  test('誰にも当たらなければ、メンバー ID の形のときだけ ID として読む', () {
    expect(idOf('U9'), 'U9');
    expect(idOf('UMEDA'), 'UMEDA');
    expect(resolveSlackAccount(members, '@すずき'), isA<SlackAccountNotFound>());
  });

  test('同じ表示名の人が複数いれば、決めない', () {
    expect(resolveSlackAccount(members, '@たなか'), isA<SlackAccountAmbiguous>());
  });

  test('前後の空白は読まない', () {
    expect(idOf(' @UMEDA '), 'U1');
  });

  test('@ を省いた表示名は、withoutAt のときだけ読む', () {
    expect(resolveSlackAccount(members, 'すずき'), isA<SlackAccountNotFound>());
    expect(idOf('UMEDA'), 'UMEDA');
  });
}
