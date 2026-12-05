part of 'package:nocsis/routes/router.dart';

const consoleDayDutyPageRoute = TypedGoRoute<ConsoleDayDutyPageRoute>(
  path: ConsoleDayDutyPageRoute.path,
);

class ConsoleDayDutyPageRoute extends GoRouteData
    with $ConsoleDayDutyPageRoute {
  static const path = '/groups/:groupId/console/day_duty';

  final String groupId;

  const ConsoleDayDutyPageRoute(this.groupId);

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) {
    return TransitionPage(
      key: state.pageKey,
      transition: .topLevel,
      child: const ConsoleDayDutyPage(),
    );
  }
}
