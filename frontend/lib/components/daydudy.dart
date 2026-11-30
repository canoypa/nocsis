import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:nocsis/components/daydudy_rotation.dart';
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

    final style = Theme.of(context).textTheme.titleMedium!;
    final names = daydudy.members.map((member) => member.name).toList();
    final iconSize = 48.sp;

    return Row(
      spacing: 8,
      children: [
        // 中央そろえのままにしない。和文の字面が下に寄っているぶん、アイコンが上がって見える。
        // ベースラインでそろえても、アイコンはさらに上がる。
        Transform.translate(
          offset: Offset(0, iconSize / 24),
          child: Icon(Symbols.person_pin, size: iconSize),
        ),
        if (names.length == 1)
          Text(names.single, style: style)
        else
          Expanded(
            child: DaydudyRotation(names: names, style: style),
          ),
      ],
    );
  }
}
