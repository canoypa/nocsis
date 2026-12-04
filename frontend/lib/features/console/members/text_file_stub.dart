import 'package:nocsis/features/console/members/text_file_type.dart';

/// 手元のテキストファイルを選ばせて、中身を返す。ブラウザでなければ何もせず null を返す
Future<TextFile?> pickTextFile({required String accept}) async => null;

/// 画面に落としたテキストファイルを受け取る。ブラウザでなければ何もしない。
/// 止める関数を返す
void Function() listenTextFileDrops({
  required void Function(bool dragging) onDragging,
  required void Function(TextFile file) onDropped,
}) => () {};

/// テキストファイルを手元に保存させる。ブラウザでなければ何もしない
void saveTextFile(TextFile file) {}
