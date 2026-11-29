import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:nocsis/providers/daydudy.dart';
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

    final style = Theme.of(context).textTheme.titleMedium;

    return Row(
      children: [
        Icon(Symbols.person_pin, size: 48.sp),
        const SizedBox(width: 8),
        Flexible(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final member in daydudy.members)
                Text(member.name, style: style),
            ],
          ),
        ),
      ],
    );
  }
}
