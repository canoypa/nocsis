import 'package:collection/collection.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/features/classroom/classes_provider.dart';
import 'package:nocsis/features/classroom/cron_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'during_class_data_provider.g.dart';

@riverpod
Future<Class?> duringClassData(Ref ref, String groupId) async {
  // 毎分更新
  ref.watch(cronProvider("* * * * *"));

  final classes = ref
      .watch(classesProvider(groupId))
      .maybeWhen(data: (data) => data, orElse: () => null);

  final now = DateTime.now();

  if (classes == null || classes.items.isEmpty) {
    return null;
  }

  final currentClass = classes.items.firstWhereOrNull(
    (e) => e.startAt.isBefore(now) && e.endAt.isAfter(now),
  );

  return currentClass;
}
