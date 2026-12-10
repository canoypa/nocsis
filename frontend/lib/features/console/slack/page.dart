import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/notice_text.dart';
import 'package:nocsis/components/page_body.dart';
import 'package:nocsis/components/segmented_list.dart';
import 'package:nocsis/components/skeleton.dart';
import 'package:nocsis/core/dialog.dart';
import 'package:nocsis/core/in_app_navigation.dart';
import 'package:nocsis/features/console/slack/remove_dialog.dart';
import 'package:nocsis/features/console/slack/scopes.dart';
import 'package:nocsis/features/console/slack/slack_integration_provider.dart';
import 'package:nocsis/generated/api_client/api.swagger.dart';
import 'package:nocsis/providers/current_group_id.dart';
import 'package:nocsis/routes/router.dart';
import 'package:riverpod_annotation/experimental/scope.dart';

@Dependencies([currentGroupId])
class ConsoleSlackPage extends ConsumerStatefulWidget {
  const ConsoleSlackPage({super.key});

  @override
  ConsumerState<ConsoleSlackPage> createState() => _ConsoleSlackPageState();
}

class _ConsoleSlackPageState extends ConsumerState<ConsoleSlackPage> {
  // 権限は Slack の管理画面のタブで変えるので、このタブへ戻ってきたら確かめ直す
  late final _lifecycle = AppLifecycleListener(
    onResume: () => ref.invalidate(
      slackIntegrationProvider(ref.read(currentGroupIdProvider)),
    ),
  );

  @override
  void initState() {
    super.initState();
    _lifecycle;
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final groupId = ref.watch(currentGroupIdProvider);
    final integration = ref.watch(slackIntegrationProvider(groupId));

    return PageBody(
      title: 'Slack 連携',
      description: 'Slack への各種通知メッセージの送信を管理します。',
      children: [
        PageSection(
          title: 'Slack app',
          children: [
            const Text('Slack app のボットトークンを登録すると、日直やイベントの知らせを Slack で受け取れます。'),
            switch (integration) {
              AsyncValue(hasError: true, hasValue: false) => const NoticeText(
                'Slack の設定を読み込めませんでした。',
              ),
              AsyncValue(:final value?) => _Integration(
                groupId: groupId,
                integration: value,
                // 読み直している間は、前の結果を出したまま権限だけを確かめ中にする
                checking: integration.isLoading,
              ),
              _ => const _Loading(),
            },
          ],
        ),
        PageSection(
          title: 'イベント通知',
          children: [
            const Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('イベント通知を受け取る'),
                Switch(value: true, onChanged: null),
              ],
            ),
            TextField(
              controller: TextEditingController(text: 'WIP'),
              enabled: false,
              decoration: const InputDecoration(
                constraints: BoxConstraints(maxWidth: 800),
                labelText: '通知時刻',
              ),
            ),
            TextField(
              controller: TextEditingController(text: 'WIP'),
              enabled: false,
              decoration: const InputDecoration(
                constraints: BoxConstraints(maxWidth: 800),
                labelText: '通知するチャンネル',
              ),
            ),
          ],
        ),
        PageSection(
          title: '日直通知',
          children: [
            const Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('日直通知を受け取る'),
                Switch(value: true, onChanged: null),
              ],
            ),
            TextField(
              controller: TextEditingController(text: 'WIP'),
              enabled: false,
              decoration: const InputDecoration(
                constraints: BoxConstraints(maxWidth: 800),
                labelText: '通知時刻',
              ),
            ),
            TextField(
              controller: TextEditingController(text: 'WIP'),
              enabled: false,
              decoration: const InputDecoration(
                constraints: BoxConstraints(maxWidth: 800),
                labelText: '通知するチャンネル',
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// 登録しているワークスペースと権限。トークンの入力は下の画面でする
class _Integration extends StatelessWidget {
  final String groupId;
  final SlackIntegration integration;
  final bool checking;

  const _Integration({
    required this.groupId,
    required this.integration,
    required this.checking,
  });

  @override
  Widget build(BuildContext context) {
    final registered = integration.registered;
    final check = integration.check;
    final workspace = check?.workspace;
    final theme = Theme.of(context);

    return SegmentedList(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            switch (check) {
              _ when !registered => const ListTile(
                title: Text('ワークスペース'),
                subtitle: Text('未登録'),
              ),
              SlackTokenCheck(authenticated: true) when workspace != null =>
                ListTile(
                  leading: _WorkspaceIcon(workspace: workspace),
                  title: Text(workspace.name),
                  subtitle: Text(
                    '${Uri.tryParse(workspace.url)?.host ?? workspace.url}\n'
                    'ボット @${check.botName ?? ''}',
                  ),
                  isThreeLine: true,
                ),
              _ => ListTile(
                title: const Text('ワークスペース'),
                subtitle: Text(
                  'トークンが無効です。新しいトークンに変更してください。',
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
            },
            Padding(
              padding: EdgeInsetsDirectional.fromSTEB(
                workspace != null ? 48 : 4,
                0,
                16,
                8,
              ),
              child: Wrap(
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: () => context.go(
                      SlackTokenPageRoute(groupId, change: registered).location,
                      extra: openedInApp,
                    ),
                    child: Text(registered ? 'トークンを変更' : 'トークンを登録'),
                  ),
                  if (registered)
                    TextButton(
                      onPressed: () => showHistoryDialog(
                        context,
                        builder: (_) =>
                            RemoveSlackIntegrationDialog(groupId: groupId),
                      ),
                      child: const Text('登録を解除'),
                    ),
                ],
              ),
            ),
          ],
        ),
        if (check?.scopes case final scopes?)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _ScopeSummary(
              checking: checking,
              scopes: scopes,
              child: SlackScopes(checking: checking, scopes: scopes),
            ),
          ),
      ],
    );
  }
}

/// 権限の一覧をたたむ。すべてあれば普段は見る必要がないので、たたんでおく
class _ScopeSummary extends StatelessWidget {
  final bool checking;
  final SlackTokenCheck$Scopes scopes;
  final Widget child;

  const _ScopeSummary({
    required this.checking,
    required this.scopes,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final allGranted =
        scopes.chatWrite &&
        scopes.usersRead &&
        scopes.channelsRead &&
        scopes.teamRead;

    return ExpansionTile(
      // 確かめ直している間は前の結果のままなので、開け閉めしない。そろったか欠けたかが変わったときだけ、開き直すかたたむ
      key: ValueKey(allGranted),
      initiallyExpanded: !allGranted,
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(bottom: 16),
      shape: const Border(),
      collapsedShape: const Border(),
      leading: checking
          ? const CheckingIndicator()
          : Icon(
              // 任意が欠けていれば、足せることが一目で分かるよう「−」にする
              !scopes.chatWrite
                  ? Symbols.cancel
                  : allGranted
                  ? Symbols.check_circle
                  : Symbols.do_not_disturb_on,
              color: !scopes.chatWrite
                  ? colors.error
                  : allGranted
                  ? colors.primary
                  : colors.onSurfaceVariant,
            ),
      title: const Text('権限'),
      children: [const Divider(height: 1), child],
    );
  }
}

/// ワークスペースのアイコン。team:read が無くて読めなければ、名前の頭文字で代わりにする
class _WorkspaceIcon extends StatelessWidget {
  final SlackTokenCheck$Workspace workspace;

  const _WorkspaceIcon({required this.workspace});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final initial = Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      color: colors.primaryContainer,
      child: Text(
        workspace.name.characters.firstOrNull ?? '',
        style: TextStyle(
          color: colors.onPrimaryContainer,
          fontSize: 18,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
    final icon = workspace.icon;

    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: icon == null
          ? initial
          : Image.network(
              icon,
              width: 40,
              height: 40,
              errorBuilder: (_, _, _) => initial,
            ),
    );
  }
}

/// 初めて開いたとき。ワークスペースと権限は1つの応答でそろって出る
class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) {
    return const Skeleton(
      child: SegmentedList(
        children: [
          ListTile(
            leading: SkeletonBlock(width: 40, height: 40, radius: 8),
            title: Align(
              alignment: AlignmentDirectional.centerStart,
              child: SkeletonBlock(width: 120),
            ),
            subtitle: Align(
              alignment: AlignmentDirectional.centerStart,
              child: SkeletonBlock(width: 200),
            ),
          ),
          ListTile(
            leading: SkeletonBlock(width: 24, height: 24, radius: 12),
            title: Align(
              alignment: AlignmentDirectional.centerStart,
              child: SkeletonBlock(width: 96),
            ),
          ),
        ],
      ),
    );
  }
}
