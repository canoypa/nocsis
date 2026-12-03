import 'package:nocsis/pages/console/members/text_file_stub.dart'
    if (dart.library.js_interop) 'package:nocsis/pages/console/members/text_file_web.dart'
    as impl;
import 'package:nocsis/pages/console/members/text_file_type.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

export 'text_file_stub.dart'
    if (dart.library.js_interop) 'text_file_web.dart'
    show listenTextFileDrops;
export 'text_file_type.dart';

part 'text_file.g.dart';

/// 手元のテキストファイルを選ばせる。テストでは、選ばれたことにするファイルに差し替える
@riverpod
PickTextFile textFilePicker(Ref ref) => impl.pickTextFile;

/// テキストファイルを手元に保存させる。テストでは、保存したものを受け取るものに差し替える
@riverpod
SaveTextFile textFileSaver(Ref ref) => impl.saveTextFile;
