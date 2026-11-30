import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:nocsis/components/daydudy_names.dart';
import 'package:nocsis/providers/daydudy.dart';
import 'package:nocsis/providers/current_group_id.dart';
import 'package:riverpod_annotation/experimental/scope.dart';

@Dependencies([currentGroupId])
class Daydudy extends ConsumerWidget {
  const Daydudy({super.key, required this.below});

  final Widget below;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groupId = ref.watch(currentGroupIdProvider);
    final daydudy = ref
        .watch(daydudyProvider(groupId))
        .maybeWhen(data: (data) => data, orElse: () => null);

    if (daydudy == null || daydudy.members.isEmpty) {
      return below;
    }

    return DaydudyNames(
      names: daydudy.members.map((member) => member.name).toList(),
      style: Theme.of(context).textTheme.titleMedium!,
      iconSize: 48.sp,
      below: below,
    );
  }
}
