import 'dart:async';

import 'package:nocsis/core/unexpected_failure.dart';
import 'package:nocsis/features/personal/home/day_schedules.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'day_schedules_provider.g.dart';

@riverpod
Future<DaySchedules> daySchedules(Ref ref, String groupId, int epochDay) async {
  final date = DateTime.fromMillisecondsSinceEpoch(
    epochDay * Duration.millisecondsPerDay - Duration.millisecondsPerHour * 9,
  );

  final from = date;
  final to = date.add(const Duration(days: 1));

  final client = await ref.read(apiClientProvider.future);

  final classesRequest = client.apiV1GroupsGroupIdClassesGet(
    groupId: groupId,
    from: from,
    to: to,
  );
  final eventsRequest = client.apiV1GroupsGroupIdEventsGet(
    groupId: groupId,
    from: from,
    to: to,
  );

  final (
    classesResponse,
    eventsResponse,
  ) = await (classesRequest, eventsRequest).wait
      .onError<ParallelWaitError<Object?, (AsyncError?, AsyncError?)>>((
        error,
        _,
      ) {
        // 包まれたままだと、通信の失敗として見分けられない
        final failure = error.errors.$1 ?? error.errors.$2!;
        Error.throwWithStackTrace(failure.error, failure.stackTrace);
      });

  if (!classesResponse.isSuccessful || classesResponse.body == null) {
    throw UnexpectedResponse(classesResponse);
  }
  if (!eventsResponse.isSuccessful || eventsResponse.body == null) {
    throw UnexpectedResponse(eventsResponse);
  }

  final newData = DaySchedules(
    classes: classesResponse.body!,
    events: eventsResponse.body!,
  );

  return newData;
}
