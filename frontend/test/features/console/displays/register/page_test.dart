import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/features/console/displays/register/code_scanner.dart';
import 'package:nocsis/features/console/displays/register/page.dart';
import 'package:nocsis/generated/api_client/api.enums.swagger.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/providers/current_group_id.dart';
import 'package:nocsis/providers/me.dart';

void main() {
  Membership membership(String id, String name) => Membership(
    group: MembershipGroup(id: id, name: name),
    permissions: Permission.values.toList(),
  );

  Future<void> pumpPage(
    WidgetTester tester, {
    required double width,
    String? code,
    List<Membership>? memberships,
  }) async {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentGroupIdProvider.overrideWithValue('g1'),
          currentUidProvider.overrideWithValue('u1'),
          meProvider('u1').overrideWith(
            (ref) async =>
                Me(memberships: memberships ?? [membership('g1', '3年1組')]),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: RegisterDisplayPage(code: code)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('スマートフォンの幅では、QR コードを読み取る枠を出す', (tester) async {
    await pumpPage(tester, width: 400);

    expect(find.byType(CodeScanner), findsOneWidget);
    expect(find.text('QR コードを読み取る'), findsOneWidget);
  });

  testWidgets('広い幅では、読み取る枠を出さない', (tester) async {
    await pumpPage(tester, width: 1280);

    expect(find.byType(CodeScanner), findsNothing);
    expect(find.text('ディスプレイに表示されているコードを入力してください。'), findsOneWidget);
  });

  testWidgets('QR コードから開いたときは、コードを入れておき、読み取る枠を出さない', (tester) async {
    await pumpPage(tester, width: 400, code: '482915');

    expect(find.byType(CodeScanner), findsNothing);
    expect(
      tester
          .widget<TextField>(find.widgetWithText(TextField, 'コード'))
          .controller!
          .text,
      '482915',
    );
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '登録'))
          .onPressed,
      isNotNull,
    );
  });

  testWidgets('登録できるグループが1つなら、グループを選ばせない', (tester) async {
    await pumpPage(tester, width: 400, code: '482915');

    expect(find.widgetWithText(DropdownMenu<String>, 'グループ'), findsNothing);
  });

  testWidgets('登録できるグループが2つ以上なら、グループを選ばせる', (tester) async {
    await pumpPage(
      tester,
      width: 400,
      code: '482915',
      memberships: [
        membership('g1', '3年1組'),
        membership('g2', '3年2組'),
        Membership(
          group: const MembershipGroup(id: 'g3', name: '見るだけ'),
          permissions: const [Permission.groupRead],
        ),
      ],
    );

    await tester.tap(find.byType(DropdownMenu<String>));
    await tester.pumpAndSettle();

    expect(find.text('3年2組'), findsWidgets);
    expect(find.text('見るだけ'), findsNothing);
  });
}
