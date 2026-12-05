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
    return TransitionPage(
      key: state.pageKey,
      transition: .forwardBackward,
      child: LicensesPage(package: package),
    );
  }
}
