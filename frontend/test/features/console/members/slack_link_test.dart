import 'package:flutter_test/flutter_test.dart';
import 'package:nocsis/features/console/members/slack_link.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';

void main() {
  const slackMembers = SlackMembers(
    listable: true,
    items: [
      SlackMember(slackUserId: 'U1', displayName: 'いち', realName: 'いちろう'),
      SlackMember(slackUserId: 'U2', displayName: 'じろ', realName: 'じろう'),
      SlackMember(slackUserId: 'U3', displayName: 'じろ', realName: 'じろきち'),
    ],
  );

  group('checkSlackImports', () {
    test('@表示名と ID を受け付け、空の値はそのまま空にする', () {
      expect(checkSlackImports(['@いち', 'U9', ''], slackMembers, {}), [
        (slackUserId: 'U1', problem: null),
        (slackUserId: 'U9', problem: null),
        (slackUserId: null, problem: null),
      ]);
    });

    test('同じ人を指す行は、すべて重複として返す', () {
      expect(checkSlackImports(['いち', 'U1', 'U2'], slackMembers, {}), [
        (slackUserId: null, problem: '「いち」が重複しています。'),
        (slackUserId: null, problem: '「U1」が重複しています。'),
        (slackUserId: 'U2', problem: null),
      ]);
    });

    test('当たる人が複数・見つからない・設定済みの値は、理由を返す', () {
      expect(
        checkSlackImports(['じろ', 'さぶ', 'いち'], slackMembers, {'U1': '生徒 一郎'}),
        [
          (slackUserId: null, problem: '「じろ」に当たる人が複数います。'),
          (slackUserId: null, problem: '「さぶ」が見つかりません。'),
          (slackUserId: null, problem: '「いち」は生徒 一郎さんに設定済みです。'),
        ],
      );
    });

    test('一覧を読めないトークンでは、名前で探せないと返す', () {
      expect(
        checkSlackImports(
          ['いち', 'U1'],
          const SlackMembers(listable: false, items: []),
          {},
        ),
        [
          (slackUserId: null, problem: '「いち」は名前で探せません。メンバー ID で書いてください。'),
          (slackUserId: 'U1', problem: null),
        ],
      );
    });
  });
}
