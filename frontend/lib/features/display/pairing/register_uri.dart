import 'package:nocsis/routes/router.dart';

/// 管理者のスマートフォンで開く登録画面
Uri registerUri(String code, {Uri? base}) =>
    (base ?? Uri.base).resolve(DisplayRegisterPageRoute(code: code).location);
