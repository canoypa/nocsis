import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:nocsis/features/classroom/daydudy_names.dart';
import 'package:nocsis/features/classroom/daydudy_provider.dart';
import 'package:nocsis/providers/current_group_id.dart';
import 'package:riverpod_annotation/experimental/scope.dart';

@Dependencies([currentGroupId])
class Daydudy extends ConsumerWidget {
  const Daydudy({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groupId = ref.watch(currentGroupIdProvider);
    final daydudy = ref
        .watch(daydudyProvider(groupId))
        .maybeWhen(data: (data) => data, orElse: () => null);

    if (daydudy == null || daydudy.members.isEmpty) {
      return const SizedBox();
    }

    return DaydudyNames(
      names: daydudy.members.map((member) => member.name).toList(),
      style: Theme.of(context).textTheme.titleMedium!,
      iconSize: 48.sp,
    );
  }
}
