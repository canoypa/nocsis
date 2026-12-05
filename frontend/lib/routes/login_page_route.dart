part of 'package:nocsis/routes/router.dart';

const loginPageRoute = TypedGoRoute<LoginPageRoute>(path: LoginPageRoute.path);

class LoginPageRoute extends GoRouteData with $LoginPageRoute {
  static const path = '/login';

  final Uri? continueUri;

  const LoginPageRoute({this.continueUri});

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) {
    return TransitionPage(
      key: state.pageKey,
      transition: .topLevel,
      child: const LoginPage(),
    );
  }
}
