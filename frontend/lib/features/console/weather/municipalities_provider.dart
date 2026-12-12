import 'package:nocsis/core/unexpected_failure.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'municipalities_provider.g.dart';

/// 天気の地点に選べる市区町村。全国地方公共団体コードの順
@riverpod
Future<List<Municipality>> municipalities(Ref ref) async {
  final client = await ref.watch(apiClientProvider.future);
  final response = await client.apiV1MunicipalitiesGet();

  if (response.isSuccessful && response.body != null) {
    return response.body!.items;
  } else {
    throw UnexpectedResponse(response);
  }
}
