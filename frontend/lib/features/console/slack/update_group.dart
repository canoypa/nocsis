import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/generated/api_client/api.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/group.dart';

/// グループの Slack の設定を変えて、読み直す。変えられたかを返す
Future<bool> updateSlackSettings(
  ProviderContainer container,
  String groupId,
  GroupPatchJson body,
) async {
  bool succeeded;
  try {
    final client = await container.read(apiClientProvider.future);
    final response = await client.apiV1GroupsIdPatch(id: groupId, body: body);
    succeeded = response.isSuccessful;
  } catch (_) {
    succeeded = false;
  }
  container.invalidate(groupProvider(groupId));
  // 読み直した設定が届くまで待つ。待たないと、画面が保存の前の値に一度戻る
  try {
    await container.read(groupProvider(groupId).future);
  } catch (_) {
    // 読み直せなくても保存はできている。画面は前の値のまま、次に開いたときに読み直す
  }
  return succeeded;
}

/// [updateSlackSettings] を、失敗を SnackBar で知らせて呼ぶ
Future<bool> updateSlackSettingsOrNotify(
  BuildContext context,
  String groupId,
  GroupPatchJson body,
) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final messenger = ScaffoldMessenger.of(context);
  final succeeded = await updateSlackSettings(container, groupId, body);
  if (!succeeded) {
    messenger.showSnackBar(const SnackBar(content: Text('設定を保存できませんでした。')));
  }
  return succeeded;
}
