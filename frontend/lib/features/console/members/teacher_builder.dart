import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/features/console/members/teachers_provider.dart';
import 'package:nocsis/routes/dialog_page.dart';

/// URL の先生が一覧にいれば作る。読み込み中は何も出さない。
/// 一覧を読めたのにいない (消された人や、URL の打ち間違い) か、読めなかったときは、開くものがないので閉じる
class TeacherBuilder extends ConsumerStatefulWidget {
  final String groupId;
  final String teacherId;
  final Widget Function(Teacher teacher) builder;

  const TeacherBuilder({
    super.key,
    required this.groupId,
    required this.teacherId,
    required this.builder,
  });

  @override
  ConsumerState<TeacherBuilder> createState() => _TeacherBuilderState();
}

class _TeacherBuilderState extends ConsumerState<TeacherBuilder> {
  /// 閉じるのは1回だけ。closeDialog は履歴を戻すので、2回呼ぶと後ろの画面まで戻る
  var _closing = false;

  @override
  Widget build(BuildContext context) {
    final teachers = ref.watch(teachersProvider(widget.groupId));
    final teacher = teachers.value
        ?.where((t) => t.id == widget.teacherId)
        .firstOrNull;
    if (teacher != null) return widget.builder(teacher);

    if (!teachers.isLoading && !_closing) {
      _closing = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) closeDialog(context);
      });
    }
    return const SizedBox.shrink();
  }
}
