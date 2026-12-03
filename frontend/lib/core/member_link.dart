import 'package:material_ui/material_ui.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';

/// 外のサービスのアカウントとの結びつけを、メンバーの画面に差し込む口。
/// メンバーの表はどのサービスかを知らず、見出しと、表に出すものだけを受け取る。
/// 作るのはサービスとの連携の側で、メンバーの画面が集めて渡す
class MemberLink {
  /// 表の見出し
  final String heading;

  /// 表の生徒の行に出すもの
  final Widget Function(BuildContext context, Member member) cell;

  const MemberLink({required this.heading, required this.cell});
}
