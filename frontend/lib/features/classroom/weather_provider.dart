import 'package:nocsis/core/unexpected_failure.dart';
import 'package:nocsis/generated/api_client/api.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/features/classroom/cron_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'weather_provider.g.dart';

@riverpod
Future<WeatherData> weather(Ref ref, String groupId) async {
  // 15分ごとに更新
  ref.watch(cronProvider("*/15 * * * *"));

  final client = await ref.read(apiClientProvider.future);

  final response = await client.apiV1GroupsGroupIdWeatherNowGet(
    groupId: groupId,
  );

  if (response.isSuccessful && response.body != null) {
    return response.body!;
  } else {
    throw UnexpectedResponse(response);
  }
}
