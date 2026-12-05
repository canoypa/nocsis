part of 'package:nocsis/routes/router.dart';

const licensesPageRoute = TypedGoRoute<LicensesPageRoute>(
  path: LicensesPageRoute.path,
);

class LicensesPageRoute extends GoRouteData with $LicensesPageRoute {
  static const path = '/licenses';

  /// 全文を開いているパッケージ。一覧と全文を並べる幅では、選び直しても同じページのまま
  /// 中身だけが変わるよう、パスでなくクエリで持つ
  final String? package;

  const LicensesPageRoute({this.package});

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) {
    return CustomTransitionPage(
      key: state.pageKey,
      child: LicensesPage(package: package),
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
