import 'package:nocsis/core/unexpected_failure.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'teachers_provider.g.dart';

@riverpod
Future<List<Teacher>> teachers(Ref ref, String groupId) async {
  final client = await ref.watch(apiClientProvider.future);
  final response = await client.apiV1GroupsGroupIdTeachersGet(groupId: groupId);

  if (response.isSuccessful && response.body != null) {
    return response.body!.items;
  } else {
    throw UnexpectedResponse(response);
  }
}
