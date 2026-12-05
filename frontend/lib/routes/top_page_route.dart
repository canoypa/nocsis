part of 'package:nocsis/routes/router.dart';

const topPageRoute = TypedGoRoute<TopPageRoute>(path: TopPageRoute.path);

class TopPageRoute extends GoRouteData with $TopPageRoute {
  static const path = '/';

  const TopPageRoute();

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) {
    return TransitionPage(
      key: state.pageKey,
      transition: .topLevel,
      child: const NoGroupPage(),
    );
  }
}
