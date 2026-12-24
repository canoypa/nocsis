part of 'package:nocsis/routes/router.dart';

const consoleDayDutyPageRoute = TypedGoRoute<ConsoleDayDutyPageRoute>(
  path: ConsoleDayDutyPageRoute.path,
  routes: [
    TypedGoRoute<DaydutyNoDutyDaysPageRoute>(
      path: DaydutyNoDutyDaysPageRoute.path,
      routes: [
        TypedGoRoute<NewDaydutyNoDutyDayPageRoute>(
          path: NewDaydutyNoDutyDayPageRoute.path,
        ),
        TypedGoRoute<EditDaydutyNoDutyDayPageRoute>(
          path: EditDaydutyNoDutyDayPageRoute.path,
        ),
      ],
    ),
    TypedGoRoute<DaydutyExclusionsPageRoute>(
      path: DaydutyExclusionsPageRoute.path,
      routes: [
        TypedGoRoute<NewDaydutyExclusionPageRoute>(
          path: NewDaydutyExclusionPageRoute.path,
        ),
        TypedGoRoute<EditDaydutyExclusionPageRoute>(
          path: EditDaydutyExclusionPageRoute.path,
        ),
      ],
    ),
    // 日付だけの段は決まった名前の段 (no_duty_days など) と重なりうるので、最後に置く
    TypedGoRoute<DaydutySwapDialogRoute>(path: DaydutySwapDialogRoute.path),
  ],
);

/// 予定の1日の日直と、ほかの日の日直の順番を入れ替えるダイアログ
class DaydutySwapDialogRoute extends GoRouteData with $DaydutySwapDialogRoute {
  static const path = ':date/swap';

  // コンソールのナビやグループの切り替えにも幕を掛けるので、グループの Navigator に出す
  static final GlobalKey<NavigatorState> $parentNavigatorKey =
      groupNavigatorKey;

  final String groupId;

  /// YYYY-MM-DD
  final String date;

  const DaydutySwapDialogRoute(this.groupId, this.date);

  @override
  Future<bool> onExit(BuildContext context, GoRouterState state) =>
      settleBeforeExit(context);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) {
    final day = parseScheduleDateParam(date);
    return DialogPage(
      key: state.pageKey,
      goParent: ConsoleDayDutyPageRoute(groupId).go,
      child: ProviderScope(
        overrides: [currentGroupIdProvider.overrideWithValue(groupId)],
        child: day == null
            ? const BasicDialogNotice(
                title: '順番の入れ替え',
                text: unexpectedProblemMessage,
              )
            : DaydutySwapDialog(date: day),
      ),
    );
  }
}

class ConsoleDayDutyPageRoute extends GoRouteData
    with $ConsoleDayDutyPageRoute {
  static const path = '/groups/:groupId/console/day_duty';

  final String groupId;

  const ConsoleDayDutyPageRoute(this.groupId);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) {
    return CustomTransitionPage(
      key: state.pageKey,
      child: ProviderScope(
        overrides: [currentGroupIdProvider.overrideWithValue(groupId)],
        child: const ConsoleDayDutyPage(),
      ),
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        return FadeThroughTransition(
          animation: animation,
          secondaryAnimation: secondaryAnimation,
          child: child,
        );
      },
    );
  }
}

/// 日直の下に開く画面。コンソールのナビやグループの切り替えより上に重ね、横へ動く
Page<void> _daydutySubpage(GoRouterState state, Widget child) =>
    CustomTransitionPage(
      key: state.pageKey,
      child: child,
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        return SharedAxisTransition(
          animation: animation,
          secondaryAnimation: secondaryAnimation,
          transitionType: SharedAxisTransitionType.horizontal,
          child: child,
        );
      },
    );

class DaydutyExclusionsPageRoute extends GoRouteData
    with $DaydutyExclusionsPageRoute {
  static const path = 'exclusions';

  static final GlobalKey<NavigatorState> $parentNavigatorKey =
      groupNavigatorKey;

  final String groupId;

  const DaydutyExclusionsPageRoute(this.groupId);

  @override
  Future<bool> onExit(BuildContext context, GoRouterState state) =>
      settleBeforeExit(context);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      _daydutySubpage(
        state,
        ProviderScope(
          overrides: [currentGroupIdProvider.overrideWithValue(groupId)],
          child: const DaydutyRulesPage(kind: RuleKind.exclusion),
        ),
      );
}

class NewDaydutyExclusionPageRoute extends GoRouteData
    with $NewDaydutyExclusionPageRoute {
  static const path = 'new';

  static final GlobalKey<NavigatorState> $parentNavigatorKey =
      groupNavigatorKey;

  final String groupId;

  const NewDaydutyExclusionPageRoute(this.groupId);

  @override
  Future<bool> onExit(BuildContext context, GoRouterState state) =>
      settleBeforeExit(context);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      _daydutySubpage(
        state,
        ProviderScope(
          overrides: [currentGroupIdProvider.overrideWithValue(groupId)],
          child: const DaydutyRuleFormPage(kind: RuleKind.exclusion),
        ),
      );
}

class EditDaydutyExclusionPageRoute extends GoRouteData
    with $EditDaydutyExclusionPageRoute {
  static const path = ':ruleId/edit';

  static final GlobalKey<NavigatorState> $parentNavigatorKey =
      groupNavigatorKey;

  final String groupId;
  final String ruleId;

  const EditDaydutyExclusionPageRoute(this.groupId, this.ruleId);

  @override
  Future<bool> onExit(BuildContext context, GoRouterState state) =>
      settleBeforeExit(context);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      _daydutySubpage(
        state,
        ProviderScope(
          overrides: [currentGroupIdProvider.overrideWithValue(groupId)],
          child: DaydutyRuleFormPage(kind: RuleKind.exclusion, ruleId: ruleId),
        ),
      );
}

class DaydutyNoDutyDaysPageRoute extends GoRouteData
    with $DaydutyNoDutyDaysPageRoute {
  static const path = 'no_duty_days';

  static final GlobalKey<NavigatorState> $parentNavigatorKey =
      groupNavigatorKey;

  final String groupId;

  const DaydutyNoDutyDaysPageRoute(this.groupId);

  @override
  Future<bool> onExit(BuildContext context, GoRouterState state) =>
      settleBeforeExit(context);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      _daydutySubpage(
        state,
        ProviderScope(
          overrides: [currentGroupIdProvider.overrideWithValue(groupId)],
          child: const DaydutyRulesPage(kind: RuleKind.noDuty),
        ),
      );
}

class NewDaydutyNoDutyDayPageRoute extends GoRouteData
    with $NewDaydutyNoDutyDayPageRoute {
  static const path = 'new';

  static final GlobalKey<NavigatorState> $parentNavigatorKey =
      groupNavigatorKey;

  final String groupId;

  const NewDaydutyNoDutyDayPageRoute(this.groupId);

  @override
  Future<bool> onExit(BuildContext context, GoRouterState state) =>
      settleBeforeExit(context);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      _daydutySubpage(
        state,
        ProviderScope(
          overrides: [currentGroupIdProvider.overrideWithValue(groupId)],
          child: const DaydutyRuleFormPage(kind: RuleKind.noDuty),
        ),
      );
}

class EditDaydutyNoDutyDayPageRoute extends GoRouteData
    with $EditDaydutyNoDutyDayPageRoute {
  static const path = ':ruleId/edit';

  static final GlobalKey<NavigatorState> $parentNavigatorKey =
      groupNavigatorKey;

  final String groupId;
  final String ruleId;

  const EditDaydutyNoDutyDayPageRoute(this.groupId, this.ruleId);

  @override
  Future<bool> onExit(BuildContext context, GoRouterState state) =>
      settleBeforeExit(context);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) =>
      _daydutySubpage(
        state,
        ProviderScope(
          overrides: [currentGroupIdProvider.overrideWithValue(groupId)],
          child: DaydutyRuleFormPage(kind: RuleKind.noDuty, ruleId: ruleId),
        ),
      );
}
