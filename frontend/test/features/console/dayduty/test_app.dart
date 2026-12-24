import 'package:chopper/chopper.dart' as chopper;
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocsis/features/console/dayduty/schedule_provider.dart';
import 'package:nocsis/generated/api_client/api.enums.swagger.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/auth.dart';
import 'package:nocsis/providers/firebase.dart';
import 'package:nocsis/providers/me.dart';
import 'package:nocsis/routes/router.dart';
import 'package:nocsis/themes/app.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../helpers/mock_api_client.dart';

const location = '/groups/g1/console/day_duty';

/// 予定の最初の日。金曜日
final today = DateTime(2026, 12, 11);

/// 実在の人と取り違えないよう、ありえない名前にする
const students = [
  'テスト 一郎',
  'テスト 二郎',
  'テスト 三郎',
  'テスト 四郎',
  'テスト 五郎',
  'テスト 六郎',
  'テスト 七郎',
  'テスト 八郎',
  'テスト 九郎',
  'テスト 十郎',
  'テスト 十一郎',
  'テスト 十二郎',
  'テスト 十三郎',
  'テスト 十四郎',
];

chopper.Response<T> response<T>(int status, [T? body]) =>
    chopper.Response(http.Response('', status), body);

DaydutySchedule$Rows$Item$Days$Item$Members$Item$IfUnavailable _ifUnavailable(
  int i,
) => DaydutySchedule$Rows$Item$Days$Item$Members$Item$IfUnavailable(
  id: 's${(i + 1) % students.length}',
  name: students[(i + 1) % students.length],
);

DaydutySchedule$Rows$Item$Days$Item$Members$Item$IfSkipped _ifSkipped(int i) =>
    DaydutySchedule$Rows$Item$Days$Item$Members$Item$IfSkipped(
      id: 's${(i + 1) % students.length}',
      name: students[(i + 1) % students.length],
    );

/// 今日から14日分、1日1人ずつ。[members] を渡すと、その日の日直を差し替える
DaydutySchedule schedule({List<String> Function(int day)? members}) =>
    _oneByOne([
      for (var i = 0; i < 14; i++)
        DaydutySchedule$Rows$Item$Days$Item(
          date: DateTime(today.year, today.month, today.day + i),
          editable: true,
          members: [
            for (final (j, name) in (members?.call(i) ?? [students[i]]).indexed)
              DaydutySchedule$Rows$Item$Days$Item$Members$Item(
                id: members == null ? 's$i' : 's$i-$j',
                name: name,
                // スキップしても日直をしない日にしても、次の人が務める
                ifSkipped: _ifSkipped(i),
                ifUnavailable: _ifUnavailable(i),
              ),
          ],
          events: const [],
        ),
    ]);

DaydutySchedule$Rows$Item$Days$Item$Events$Item$Members$Item _person(int i) =>
    DaydutySchedule$Rows$Item$Days$Item$Events$Item$Members$Item(
      id: 's$i',
      name: students[i],
    );

DaydutySchedule$Rows$Item$Days$Item$Events$Item$Result _result(int i) =>
    DaydutySchedule$Rows$Item$Days$Item$Events$Item$Result(
      id: 's$i',
      name: students[i],
    );

/// 12/14 に テスト 四郎 をスキップした後の予定。テスト 五郎 が務める
DaydutySchedule skipped() {
  final before = schedule();
  return before.withDays([
    for (final day in before.days)
      day.date == DateTime(2026, 12, 14)
          ? day.copyWith(
              members: [
                DaydutySchedule$Rows$Item$Days$Item$Members$Item(
                  id: 's4',
                  name: 'テスト 五郎',
                  ifSkipped: _ifSkipped(4),
                  ifUnavailable: _ifUnavailable(4),
                ),
              ],
              events: [
                DaydutySchedule$Rows$Item$Days$Item$Events$Item(
                  kind:
                      DaydutySchedule$Rows$Item$Days$Item$Events$ItemKind.skip,
                  members: [_person(3)],
                  result: _result(4),
                  recordId: 'r1',
                ),
              ],
            )
          : day,
  ]);
}

/// スキップ、入れ替え、日直をしない日が重なった日 (12/11) と、日直のない日 (12/12、12/13) のある予定。
/// 12/11 は テスト 一郎 をスキップし、テスト 二郎 と テスト 三郎 の順番を入れ替え、テスト 三郎 はこの日が日直をしない日
DaydutySchedule changed() {
  final before = schedule();
  DaydutySchedule$Rows$Item$Days$Item$Events$Item event(
    DaydutySchedule$Rows$Item$Days$Item$Events$ItemKind kind,
    List<int> people,
    int? result, {
    String? recordId,
    String? rule,
    String? summary,
  }) => DaydutySchedule$Rows$Item$Days$Item$Events$Item(
    kind: kind,
    members: [for (final i in people) _person(i)],
    result: result == null ? null : _result(result),
    recordId: recordId,
    rule: rule == null
        ? null
        : DaydutySchedule$Rows$Item$Days$Item$Events$Item$Rule(
            id: rule,
            summary: summary,
          ),
  );
  return before.withDays([
    for (final (i, day) in before.days.indexed)
      switch (i) {
        0 => day.copyWith(
          members: [
            DaydutySchedule$Rows$Item$Days$Item$Members$Item(
              id: 's1',
              name: students[1],
              ifSkipped: _ifSkipped(3),
              ifUnavailable: _ifUnavailable(3),
            ),
          ],
          events: [
            event(
              DaydutySchedule$Rows$Item$Days$Item$Events$ItemKind.skip,
              [0],
              1,
              recordId: 'r1',
            ),
            event(
              DaydutySchedule$Rows$Item$Days$Item$Events$ItemKind.swap,
              [1, 2],
              2,
              recordId: 'r2',
            ),
            event(
              DaydutySchedule$Rows$Item$Days$Item$Events$ItemKind.unavailable,
              [2],
              1,
              rule: 'x1',
              summary: '部活の大会',
            ),
          ],
        ),
        1 || 2 => day.copyWith(
          members: const [],
          events: [
            event(
              DaydutySchedule$Rows$Item$Days$Item$Events$ItemKind.noDuty,
              [],
              null,
              rule: 'n1',
              summary: '週末',
            ),
          ],
          ifAdded: DaydutySchedule$Rows$Item$Days$Item$IfAdded(
            id: 's$i',
            name: students[i],
          ),
        ),
        _ => day,
      },
  ]);
}

/// 1日を1行ずつにした予定
DaydutySchedule _oneByOne(Iterable<ScheduleDay> days) => DaydutySchedule(
  rows: [
    for (final day in days) ScheduleRow(days: [day], openEnded: false),
  ],
);

extension ScheduleDaysForTest on DaydutySchedule {
  List<ScheduleDay> get days => [for (final row in rows) ...row.days];

  /// 折り畳んだ行の理由を、前の行から順に差し替える
  DaydutySchedule withReasons(List<String> reasons) {
    final left = [...reasons];
    return copyWith(
      rows: [
        for (final row in rows)
          if (row.isFolded) row.withReason(left.removeAt(0)) else row,
      ],
    );
  }

  DaydutySchedule withDays(List<ScheduleDay> days) => _oneByOne(days);
}

extension on ScheduleRow {
  ScheduleRow withReason(String reason) => copyWith(
    days: [
      for (final day in days)
        day.copyWith(
          events: [
            for (final event in day.events)
              event.copyWith(rule: event.rule?.copyWith(summary: reason)),
          ],
        ),
    ],
  );
}

/// 日直を追加した日の行。[longBreak] に渡す
const added = 0;

/// [from] (既定は 12/16) から長い休みのある予定。[breakRows] は休みの間の行で、1行ごとの日数か [added]。
/// 休みの名前は [name]。休みのほかに、1日1人ずつ、[added] と合わせて14日分を並べる
DaydutySchedule longBreak({
  DateTime? from,
  List<int> breakRows = const [23],
  bool openEnded = false,
  String? name = '冬休み',
}) {
  final template = schedule().days.first;
  final breakStart = from ?? DateTime(2026, 12, 16);
  var date = today;
  var turn = 0;

  ScheduleDay next({bool noDuty = false, bool isAdded = false}) {
    final day = date;
    date = DateTime(day.year, day.month, day.day + 1);
    if (noDuty) {
      return template.copyWith(
        date: day,
        members: const [],
        events: [
          DaydutySchedule$Rows$Item$Days$Item$Events$Item(
            kind: DaydutySchedule$Rows$Item$Days$Item$Events$ItemKind.noDuty,
            members: const [],
            rule: DaydutySchedule$Rows$Item$Days$Item$Events$Item$Rule(
              id: 'n1',
              summary: name,
            ),
          ),
        ],
        ifAdded: const DaydutySchedule$Rows$Item$Days$Item$IfAdded(
          id: 's5',
          name: 'テスト 六郎',
        ),
      );
    }
    final i = turn++;
    return template.copyWith(
      date: day,
      members: [
        DaydutySchedule$Rows$Item$Days$Item$Members$Item(
          id: 's$i',
          name: students[i],
          ifSkipped: _ifSkipped(i),
          ifUnavailable: _ifUnavailable(i),
        ),
      ],
      events: [
        if (isAdded)
          DaydutySchedule$Rows$Item$Days$Item$Events$Item(
            kind: DaydutySchedule$Rows$Item$Days$Item$Events$ItemKind.add,
            members: const [],
            result: _result(i),
            recordId: 'r1',
          ),
      ],
    );
  }

  ScheduleRow single(ScheduleDay day) =>
      ScheduleRow(days: [day], openEnded: false);

  final rows = <ScheduleRow>[];
  while (date.isBefore(breakStart)) {
    rows.add(single(next()));
  }
  for (final count in breakRows) {
    rows.add(
      count == added
          ? single(next(isAdded: true))
          : ScheduleRow(
              days: [for (var i = 0; i < count; i++) next(noDuty: true)],
              openEnded: openEnded,
            ),
    );
  }
  while (!openEnded && turn < students.length) {
    rows.add(single(next()));
  }
  return DaydutySchedule(rows: rows);
}

/// 管理者として、日直の画面の URL を開くアプリ
class DaydutyTestApp {
  final mockApi = MockApi();
  late final ProviderContainer container;

  DaydutyTestApp() {
    SharedPreferences.setMockInitialValues({});
    when(() => mockApi.apiV1MeGet()).thenAnswer(
      (_) async => response(
        200,
        Me(
          memberships: [
            Membership(
              group: const MembershipGroup(id: 'g1', name: '3年1組'),
              permissions: Permission.values.skip(1).toList(),
            ),
          ],
        ),
      ),
    );
    answer(response(200, schedule()));
    answerStudents(students);
    // 日のシートは決まりの名前を読む。決まりの画面のテストは自分で差し替える
    when(() => mockApi.apiV1GroupsGroupIdDaydutyRulesGet(groupId: 'g1'))
        .thenAnswer((_) async => response(200, const DaydutyRules(items: [])));
    container = ProviderContainer(
      overrides: [
        firebaseAuthProvider.overrideWithValue(
          MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: 'u1')),
        ),
        // モックユーザーのアバターは外部の画像で、テストでは読み込めずに失敗する
        authProvider.overrideWith((ref) => const Stream.empty()),
        apiClientProvider.overrideWith((ref) async => mockApi),
        currentUidProvider.overrideWithValue('u1'),
        scheduleStartProvider.overrideWithValue(today),
      ],
      retry: (_, _) => null,
    );
  }

  void answer(chopper.Response<DaydutySchedule> result) =>
      answerWith(() async => result);

  void answerWith(
    Future<chopper.Response<DaydutySchedule>> Function() result,
  ) => when(
    () =>
        mockApi.apiV1GroupsGroupIdDaydutyScheduleGet(groupId: 'g1', count: 14),
  ).thenAnswer((_) => result());

  /// g2 にも入っていて、予定と生徒は g1 と同じにする
  void answerSameInOtherGroup() {
    when(() => mockApi.apiV1MeGet()).thenAnswer(
      (_) async => response(
        200,
        Me(
          memberships: [
            for (final (id, name) in [('g1', '3年1組'), ('g2', '3年2組')])
              Membership(
                group: MembershipGroup(id: id, name: name),
                permissions: Permission.values.skip(1).toList(),
              ),
          ],
        ),
      ),
    );
    when(
      () => mockApi.apiV1GroupsGroupIdDaydutyScheduleGet(
        groupId: 'g2',
        count: 14,
      ),
    ).thenAnswer(
      (_) => mockApi.apiV1GroupsGroupIdDaydutyScheduleGet(
        groupId: 'g1',
        count: 14,
      ),
    );
    when(() => mockApi.apiV1GroupsGroupIdMembersGet(groupId: 'g2'))
        .thenAnswer((_) => mockApi.apiV1GroupsGroupIdMembersGet(groupId: 'g1'));
  }

  void answerStudents(List<String> names) =>
      when(() => mockApi.apiV1GroupsGroupIdMembersGet(groupId: 'g1'))
          .thenAnswer(
            (_) async => response(
              200,
              Members(
                items: [
                  for (final (i, name) in names.indexed)
                    Member(id: 's$i', number: i + 1, name: name),
                ],
              ),
            ),
          );

  Future<void> pump(
    WidgetTester tester, {
    Size? size,
    bool settle = true,
    String path = location,
  }) async {
    tester.view.physicalSize = size ?? const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.binding.platformDispatcher.defaultRouteNameTestValue = path;
    addTearDown(
      tester.binding.platformDispatcher.clearDefaultRouteNameTestValue,
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: Consumer(
          builder: (context, ref, child) => MaterialApp.router(
            debugShowCheckedModeBanner: false,
            theme: lightTheme,
            locale: const Locale('ja'),
            supportedLocales: const [Locale('ja')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            routerConfig: ref.watch(routerProvider),
          ),
        ),
      ),
    );
    // 読み込み中の skeleton は明滅し続けるので、待ち終わらない
    settle ? await tester.pumpAndSettle() : await tester.pump();
  }

  String get currentLocation =>
      container.read(routerProvider).routeInformationProvider.value.uri.path;

  void dispose() => container.dispose();
}
