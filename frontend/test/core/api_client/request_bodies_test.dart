import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nocsis/core/api_client/member_move.dart';
import 'package:nocsis/generated/api_client/api.swagger.dart';

// swagger/api.json は backend の検証 (zod) から書き出したもので、CI が backend と
// ずれていないかを見ている。送る JSON をこれに当てれば、backend の検証に当てたのと同じ形になる。
final _spec = jsonDecode(
  File('swagger/api.json').readAsStringSync(),
) as Map<String, dynamic>;
final _schemas =
    (_spec['components'] as Map<String, dynamic>)['schemas']
        as Map<String, dynamic>;

/// 本文に使うモデルを、画面と同じく必須の項目だけを指定して作る。
/// 指定しない項目をどう送るかを確かめたいので、任意の項目は指定しない
final Map<String, Object Function()> _bodies = {
  'GroupPatchJson': () => const GroupPatchJson(name: '3年1組'),
  'GroupCalendarPutJson': () => const GroupCalendarPutJson(
    calendarId: 'events@group.calendar.google.com',
  ),
  'DisplayCreateJson': () => const DisplayCreateJson(code: '123456'),
  'DisplayPatchJson': () => const DisplayPatchJson(name: 'ディスプレイ 1'),
  'MembersCreateJson': () => const MembersCreateJson(names: ['テスト 太郎']),
  'MembersOrderJson': () => const MembersOrderJson(
    moves: [
      MemberMove(id: 'm1', after: null),
      MemberMove(id: 'm2', after: 'm1'),
    ],
  ),
  'MembersDeleteJson': () => const MembersDeleteJson(ids: ['m1']),
  'MemberPatchJson': () => const MemberPatchJson(name: 'テスト 太郎'),
  'SlackLinkPutJson': () => const SlackLinkPutJson(slackUserId: 'U1'),
  'SlackBotTokenJson': () =>
      const SlackBotTokenJson(token: 'xoxb-1234-5678-abcdef'),
  'TeacherCreateJson': () => const TeacherCreateJson(name: 'テスト 先生'),
  'TeachersDeleteJson': () => const TeachersDeleteJson(ids: ['t1']),
  'TeacherPatchJson': () => const TeacherPatchJson(name: 'テスト 先生'),
  'GoogleAccountPutJson': () =>
      const GoogleAccountPutJson(accessToken: 'token'),
  'DaydutyRuleInput': () => const DaydutyRuleInput(member: 's1'),
  'DaydutyRulePatchJson': () => const DaydutyRulePatchJson(enabled: false),
  'DaydutySkipCreateJson': () =>
      DaydutySkipCreateJson(date: DateTime(2026, 12, 14), member: 's1'),
  'DaydutySwapCreateJson': () => DaydutySwapCreateJson(
    date: DateTime(2026, 12, 14),
    member: 's1',
    partner: DaydutySwapCreateJson$Partner(
      date: DateTime(2026, 12, 16),
      member: 's2',
    ),
  ),
  'DaydutyAdditionCreateJson': () =>
      DaydutyAdditionCreateJson(date: DateTime(2026, 12, 19)),
  'EventInput': () => EventInput(
    title: 'テスト保護者会',
    start: EventTimeInput(dateTime: DateTime.utc(2027, 1, 6, 1)),
    end: EventTimeInput(dateTime: DateTime.utc(2027, 1, 6, 2)),
  ),
  'ClientError': () => const ClientError(
    message: 'message',
    stack: 'stack',
    commit: '0123456789abcdef0123456789abcdef01234567',
    compiler: ClientErrorCompiler.dart2wasm,
    path: '/',
  ),
};

Set<String> _requestBodySchemaNames() => {
  for (final operations in (_spec['paths'] as Map<String, dynamic>).values)
    for (final operation in (operations as Map<String, dynamic>).values)
      if ((operation as Map<String, dynamic>)['requestBody'] case {
        'content': final Map<String, dynamic> content,
      })
        for (final media in content.values)
          if (media case {'schema': {r'$ref': final String ref}})
            ref.split('/').last,
};

/// 本文の形のずれ (型、null、必須の項目、知らない項目) だけを見る。
/// 文字数などの値の検証は backend のテストが受け持つ
List<String> _violations(
  Object? value,
  Map<String, dynamic> schema,
  String at,
) {
  if (schema[r'$ref'] case final String ref) {
    return _violations(
      value,
      _schemas[ref.split('/').last] as Map<String, dynamic>,
      at,
    );
  }
  if (schema['anyOf'] ?? schema['oneOf'] case final List<dynamic> branches) {
    final ok = branches.any(
      (branch) =>
          _violations(value, branch as Map<String, dynamic>, at).isEmpty,
    );
    return ok ? [] : ['$at がどの候補の形にも合わない'];
  }
  final types = switch (schema['type']) {
    final String type => [type],
    final List<dynamic> types => types.cast<String>(),
    _ => <String>[],
  };
  if (value == null) {
    return types.contains('null') ? [] : ['$at が null'];
  }
  if (types.contains('object')) {
    if (value is! Map<String, dynamic>) return ['$at がオブジェクトでない'];
    final properties =
        (schema['properties'] as Map<String, dynamic>?) ?? const {};
    final required = (schema['required'] as List<dynamic>?) ?? const [];
    return [
      for (final key in required)
        if (!value.containsKey(key)) '$at.$key がない',
      for (final MapEntry(:key, value: item) in value.entries)
        if (properties[key] case final Map<String, dynamic> property)
          ..._violations(item, property, '$at.$key')
        else
          '$at.$key は仕様にない',
    ];
  }
  if (types.contains('array')) {
    if (value is! List<dynamic>) return ['$at が配列でない'];
    return [
      for (final (index, item) in value.indexed)
        ..._violations(
          item,
          schema['items'] as Map<String, dynamic>,
          '$at[$index]',
        ),
    ];
  }
  final matches = switch (value) {
    String() => types.contains('string'),
    num() => types.contains('number') || types.contains('integer'),
    bool() => types.contains('boolean'),
    _ => false,
  };
  return matches ? [] : ['$at の型が仕様と違う ($types)'];
}

bool _allowsNull(Map<String, dynamic> schema) => switch (schema) {
  {'type': final List<dynamic> types} => types.contains('null'),
  {'type': 'null'} => true,
  {'anyOf': final List<dynamic> branches} ||
  {
    'oneOf': final List<dynamic> branches,
  } => branches.any((branch) => _allowsNull(branch as Map<String, dynamic>)),
  _ => false,
};

void main() {
  test('本文を送るすべての API について、確かめるモデルがある', () {
    expect(_bodies.keys.toSet(), _requestBodySchemaNames());
  });

  // 生成のモデルは null の項目を送らない (build.yaml の include_if_null) ので、
  // 任意で null も取る項目は、null を送って消すことができない。足すときは member_move.dart のように手で書く
  test('本文に、任意で null も取る項目がない', () {
    final found = [
      for (final name in _requestBodySchemaNames())
        if (_schemas[name] case {
          'properties': final Map<String, dynamic> properties,
        })
          for (final MapEntry(:key, value: property) in properties.entries)
            if (!((_schemas[name] as Map<String, dynamic>)['required']
                            as List<dynamic>? ??
                        const [])
                    .contains(key) &&
                _allowsNull(property as Map<String, dynamic>))
              '$name.$key',
    ];

    expect(found, isEmpty);
  });

  for (final MapEntry(key: name, value: build) in _bodies.entries) {
    test('$name を、指定していない項目を除いて仕様どおりの JSON で送る', () {
      final json = jsonDecode(jsonEncode(build()));

      expect(
        _violations(json, _schemas[name] as Map<String, dynamic>, name),
        isEmpty,
      );
    });
  }
}
