import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/features/console/members/members_provider.dart';
import 'package:nocsis/routes/dialog_page.dart';

/// URL の生徒が一覧にいれば作る。読み込み中は何も出さない。
/// 一覧を読めたのにいない (消された人や、URL の打ち間違い) か、読めなかったときは、開くものがないので閉じる
class MemberBuilder extends ConsumerStatefulWidget {
  final String groupId;
  final String memberId;
  final Widget Function(Member member) builder;

  const MemberBuilder({
    super.key,
    required this.groupId,
    required this.memberId,
    required this.builder,
  });

  @override
  ConsumerState<MemberBuilder> createState() => _MemberBuilderState();
}

class _MemberBuilderState extends ConsumerState<MemberBuilder> {
  /// 閉じるのは1回だけ。closeDialog は履歴を戻すので、2回呼ぶと後ろの画面まで戻る
  var _closing = false;

  @override
  Widget build(BuildContext context) {
    final members = ref.watch(membersProvider(widget.groupId));
    final member = members.value
        ?.where((m) => m.id == widget.memberId)
        .firstOrNull;
    if (member != null) return widget.builder(member);

    if (!members.isLoading && !_closing) {
      _closing = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) closeDialog(context);
      });
    }
    return const SizedBox.shrink();
  }
}
