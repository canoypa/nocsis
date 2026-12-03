import 'package:material_ui/material_ui.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';

/// 外のサービスのアカウントとの結びつけを、メンバーの画面に差し込む口。
/// メンバーの表はどのサービスかを知らず、見出しと、表に出すものと、追加・編集の欄だけを受け取る。
/// 作るのはサービスとの連携の側で、メンバーの画面が集めて渡す
class MemberLink {
  /// 表の見出しと、欄の名前
  final String heading;

  /// 表の生徒の行に出すもの。見るだけで、変えるのは追加・編集のダイアログ
  final Widget Function(BuildContext context, Member member) cell;

  /// 追加・編集のダイアログに出す欄。追加のときの member は null。
  /// 入力が変わるたびに onChanged で、保存できるかと保存の仕方を知らせる
  final Widget Function(
    BuildContext context,
    Member? member,
    ValueChanged<MemberLinkEdit> onChanged,
  )
  field;

  /// 表から追加するときに、表でこの連携に使う列の値を、上の行から順に受け取る。
  /// 行ごとに、取り込む前に見せるものと、保存の仕方を返す
  final List<MemberLinkImport> Function(List<String> values) import;

  const MemberLink({
    required this.heading,
    required this.cell,
    required this.field,
    required this.import,
  });
}

/// 表から追加するときの、1行の値
class MemberLinkImport {
  /// 取り込む前の一覧に出すもの。使えない値や空のときは null
  final Widget? preview;

  /// 使えない値の理由。「「値」は〜。」の文で、見出しは一覧の側が前に付ける
  final String? problem;

  final MemberLinkEdit edit;

  const MemberLinkImport({this.preview, this.problem, required this.edit});
}

/// 欄に入れた内容
class MemberLinkEdit {
  /// 保存できる入力か
  final bool valid;

  /// 変えたときに、生徒の ID を受けて保存する。成功したかを返す。変えていなければ null
  final Future<bool> Function(String memberId)? save;

  const MemberLinkEdit({required this.valid, this.save});

  /// 変えていれば保存する。投げた例外も失敗として返す
  Future<bool> saveFor(String memberId) async {
    try {
      return await save?.call(memberId) ?? true;
    } catch (_) {
      return false;
    }
  }
}

/// ダイアログに並べた欄の入力を、まとめて持つ
class MemberLinkEdits {
  final _edits = <int, MemberLinkEdit>{};

  void set(int index, MemberLinkEdit edit) => _edits[index] = edit;

  bool get valid => _edits.values.every((edit) => edit.valid);

  bool get changed => _edits.values.any((edit) => edit.save != null);

  /// 変えた欄を順に保存する。1つでも失敗すれば false
  Future<bool> save(String memberId) async {
    var succeeded = true;
    for (final edit in _edits.values) {
      if (!await edit.saveFor(memberId)) succeeded = false;
    }
    return succeeded;
  }
}
