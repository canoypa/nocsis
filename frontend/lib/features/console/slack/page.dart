import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/notice_text.dart';
import 'package:nocsis/components/page_body.dart';
import 'package:nocsis/components/problem_notice.dart';
import 'package:nocsis/core/page_operation.dart';
import 'package:nocsis/components/segmented_list.dart';
import 'package:nocsis/components/skeleton.dart';
import 'package:nocsis/core/dialog.dart';
import 'package:nocsis/core/in_app_navigation.dart';
import 'package:nocsis/features/console/slack/remove_dialog.dart';
import 'package:nocsis/features/console/slack/scopes.dart';
import 'package:nocsis/features/console/slack/slack_channels_provider.dart';
import 'package:nocsis/features/console/slack/slack_notification_results_provider.dart';
import 'package:nocsis/features/console/slack/update_group.dart';
import 'package:nocsis/providers/group.dart';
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
  // 権限は Slack のタブで足すので、このタブへ戻ってきたら確かめ直す。開いたまま翌朝の通知を送ることもあるので、送った結果も読み直す
  late final _lifecycle = AppLifecycleListener(
    onResume: () {
      final groupId = ref.read(currentGroupIdProvider);
      ref
        ..invalidate(slackIntegrationProvider(groupId))
        ..invalidate(slackNotificationResultsProvider(groupId));
    },
  );

  // 押した向きを、保存が済んで読み直した設定が届くまで出す。保存中もスイッチは押せるままにし、
  // 送り先の行も押した向きに合わせて、使えるかどうかが行き来しないようにする
  bool? _daydutyPending;
  bool? _eventPending;
  int _daydutyAsked = 0;
  int _eventAsked = 0;
  Future<void> _daydutySaving = Future.value();
  Future<void> _eventSaving = Future.value();

  @override
  void initState() {
    super.initState();
    _lifecycle;
  }

  Future<void> _changeDayduty(String groupId, bool value) async {
    final asked = ++_daydutyAsked;
    setState(() => _daydutyPending = value);
    // 続けて押したときに、前の保存より先に届いて上書きされないよう、押した順に送る
    final container = ProviderScope.containerOf(context, listen: false);
    final saving = _daydutySaving.then(
      (_) => updateSlackSettings(
        container,
        groupId,
        GroupPatchJson(daydutyNotificationEnabled: value),
      ),
    );
    _daydutySaving = saving;
    // 順番を待つ間も、画面から離れるのを待たせる
    await runPageOperation(context, () => saving);
    // 続けて押していれば、最後の保存が済むまで押した向きのままにする
    if (mounted && asked == _daydutyAsked) {
      setState(() => _daydutyPending = null);
    }
  }

  Future<void> _changeEvent(String groupId, bool value) async {
    final asked = ++_eventAsked;
    setState(() => _eventPending = value);
    // 続けて押したときに、前の保存より先に届いて上書きされないよう、押した順に送る
    final container = ProviderScope.containerOf(context, listen: false);
    final saving = _eventSaving.then(
      (_) => updateSlackSettings(
        container,
        groupId,
        GroupPatchJson(eventNotificationEnabled: value),
      ),
    );
    _eventSaving = saving;
    // 順番を待つ間も、画面から離れるのを待たせる
    await runPageOperation(context, () => saving);
    if (mounted && asked == _eventAsked) {
      setState(() => _eventPending = null);
    }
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
    final groupValue = ref.watch(groupProvider(groupId));
    final group = groupValue.value;
    final groupFailed = groupValue.hasError && !groupValue.hasValue;
    // スイッチや送り先が使えるかもトークンの登録で決まるので、両方そろうまでは読み込み中にする。
    // 登録を読めなければ、保存した値を出したまま変えさせない
    final registered = switch (integration) {
      _ when group == null => null,
      AsyncValue(:final value?) => value.registered,
      AsyncValue(hasError: true) => false,
      _ => null,
    };
    final integrationFailed = integration.hasError && !integration.hasValue;
    final channelsReadable =
        integration.value?.check?.scopes?.channelsRead ?? false;
    // 送った結果は補いの知らせなので、読めなければ出さない
    final results = registered == true
        ? ref.watch(slackNotificationResultsProvider(groupId)).value
        : null;
    final daydutyEnabled = group == null
        ? null
        : _daydutyPending ?? group.daydutyNotificationEnabled;
    final eventEnabled = group == null
        ? null
        : _eventPending ?? group.eventNotificationEnabled;
    final daydutyFailure = switch (results?.dayduty) {
      final result? when result.failed && daydutyEnabled == true =>
        _daydutyFailureMessage(result),
      _ => null,
    };
    // 送り先を替えていれば、前の送り先での失敗は当てはまらない
    final eventFailure = switch (results?.events) {
      final result?
          when result.failed &&
              eventEnabled == true &&
              result.channelId == group?.slackEventChannelId =>
        _eventFailureMessage(result),
      _ => null,
    };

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
                unexpectedProblemMessage,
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
          title: '日直の通知',
          children: [
            _Description(
              '毎朝 7 時に、その日の日直が誰かを、日直本人と先生に Slack の DM で知らせます。',
              failure: daydutyFailure,
            ),
            if (groupFailed)
              const NoticeText(unexpectedProblemMessage)
            else
              SegmentedList(
                children: [
                  _NotificationSwitch(
                    title: '日直を通知する',
                    registered: registered,
                    showSaved: integrationFailed,
                    value: daydutyEnabled,
                    onChanged: (value) => _changeDayduty(groupId, value),
                  ),
                ],
              ),
          ],
        ),
        PageSection(
          title: 'イベントの通知',
          children: [
            _Description(
              '毎朝 7 時に、その日のカレンダーのイベントを、Slack のチャンネルに知らせます。',
              failure: eventFailure,
            ),
            if (groupFailed)
              const NoticeText(unexpectedProblemMessage)
            else
              SegmentedList(
                children: [
                  _NotificationSwitch(
                    title: '当日のイベントを通知する',
                    registered: registered,
                    showSaved: integrationFailed,
                    value: eventEnabled,
                    onChanged: (value) => _changeEvent(groupId, value),
                  ),
                  _EventChannel(
                    groupId: groupId,
                    registered: registered,
                    showSaved: integrationFailed,
                    channelsReadable: channelsReadable,
                    group: group,
                    eventEnabled:
                        _eventPending ?? group?.eventNotificationEnabled,
                  ),
                ],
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
          _ScopeSummary(
            checking: checking,
            scopes: scopes,
            child: SlackScopes(checking: checking, scopes: scopes),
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
        scopes.chatWriteCustomize &&
        scopes.usersRead &&
        scopes.channelsRead &&
        scopes.teamRead;

    return ExpansionTile(
      // 確かめ直している間は前の結果のままなので、開け閉めしない。そろったか欠けたかが変わったときだけ、開き直すかたたむ
      key: ValueKey(allGranted),
      initiallyExpanded: !allGranted,
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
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

/// 通知のスイッチ。押したらすぐ保存し、保存を待つ間も押した向きで出す
class _NotificationSwitch extends StatelessWidget {
  final String title;

  /// トークンを登録しているか。読み込むまでは null
  final bool? registered;

  /// 登録を読めなかったとき。保存した値を、変えられない形で出す
  final bool showSaved;

  /// 読み込むまでは null
  final bool? value;
  final ValueChanged<bool> onChanged;

  const _NotificationSwitch({
    required this.title,
    required this.registered,
    required this.showSaved,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final registered = this.registered;
    final value = this.value;
    if (registered == null || value == null) {
      // 入り切りも使えるかどうかもデータで決まるので、読み込むまでは仮の値を出さず、使えない見た目にする
      return ListTile(
        enabled: false,
        title: Text(title),
        trailing: const Skeleton(
          child: SkeletonBlock(width: 52, height: 32, radius: 16),
        ),
      );
    }
    return SwitchListTile(
      title: Text(title),
      value: (registered || showSaved) && value,
      onChanged: registered ? onChanged : null,
    );
  }
}

/// イベントの通知の送り先。チャンネルの一覧を読めれば名前を、読めなければ ID を出す
class _EventChannel extends ConsumerWidget {
  final String groupId;
  final bool? registered;

  /// 登録を読めなかったとき。保存した送り先を出す
  final bool showSaved;
  final bool channelsReadable;
  final Group? group;

  /// イベントの通知が入っているか。スイッチを押した向きを、保存を待たずに反映する
  final bool? eventEnabled;

  const _EventChannel({
    required this.groupId,
    required this.registered,
    required this.showSaved,
    required this.channelsReadable,
    required this.group,
    required this.eventEnabled,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final group = this.group;
    final registered = this.registered;
    final channelId = group?.slackEventChannelId ?? '';
    final channels = registered == true && channelsReadable
        ? ref.watch(slackChannelsProvider(groupId))
        : null;
    final enabled = registered == true && eventEnabled == true;

    final channel = channels?.value?.items
        .where((c) => c.id == channelId)
        .firstOrNull;
    final String? name = switch (channels) {
      _ when channelId.isEmpty => '未設定',
      null => channelId,
      AsyncValue(hasValue: true) =>
        channel == null ? channelId : '# ${channel.name}',
      AsyncValue(hasError: true) => channelId,
      _ => null,
    };
    // 送り先に送れるか (Slack app が入っているか、アーカイブしていないかなど) は、送ってみるまで
    // 確かには分からないので、ここでは確かめない
    final problem = enabled && channelId.isEmpty ? '通知には送り先が必要です。' : null;

    return ListTile(
      enabled: enabled,
      isThreeLine: problem != null,
      // M3 の Lists は、88dp 未満の行では末尾を縦の中央に、88dp 以上 (3行) では上にそろえる。
      // 補足を Column にしているので、2行のときも Flutter は中央にそろえない
      titleAlignment: problem != null
          ? ListTileTitleAlignment.top
          : ListTileTitleAlignment.center,
      title: const Text('送り先のチャンネル'),
      subtitle: registered == null || group == null || name == null
          ? const Skeleton(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: SkeletonBlock(width: 96),
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(registered || showSaved ? name : '未設定'),
                if (problem != null)
                  Text(
                    problem,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ),
      trailing: TextButton(
        onPressed: enabled
            ? () => context.go(
                SlackChannelPageRoute(groupId).location,
                extra: openedInApp,
              )
            : null,
        child: const Text('変更'),
      ),
    );
  }
}

/// 通知の説明と、その下に最後に送れなかったことの知らせ
class _Description extends StatelessWidget {
  final String text;
  final String? failure;

  const _Description(this.text, {required this.failure});

  @override
  Widget build(BuildContext context) {
    final failure = this.failure;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 16,
      children: [
        Text(text),
        if (failure != null) ProblemNotice(message: failure),
      ],
    );
  }
}

// 通知を切っている間は送らないので、入れ直したときの結果は前の年のこともある
String _day(DateTime date) => date.year == DateTime.now().year
    ? '${date.month}月${date.day}日'
    : '${date.year}年${date.month}月${date.day}日';

/// イベントの通知を送れなかった知らせ。管理者が直せる理由だけを書く
String _eventFailureMessage(SlackNotificationResults$Events result) {
  final reason = switch (result.reason) {
    SlackSendFailureReason.notInChannel => 'Slack app がチャンネルに入っていません。',
    SlackSendFailureReason.archived => 'チャンネルがアーカイブされています。',
    SlackSendFailureReason.restricted => 'チャンネルに投稿できる人が限られています。',
    _ => '',
  };
  return '${_day(result.date)}の通知を送信できませんでした。$reason';
}

/// 日直の通知を送れなかった知らせ。人が増えても長くならないよう、名前は1人だけ出し、残りは人数にする
String _daydutyFailureMessage(SlackNotificationResults$Dayduty result) {
  final members = result.failedMembers;
  // 抜けたか消したメンバーは名前が無い
  final named = members.where((m) => m.name != null).firstOrNull;
  final to = switch (named) {
    _ when members.isEmpty => '',
    null => '、${members.length}人に',
    _ when members.length == 1 => '、${named.name}さんに',
    _ => '、${named.name}さんほか ${members.length - 1}人に',
  };
  final reason = result.reason == SlackSendFailureReason.cannotDm
      ? 'DM を送れません。'
      : '';
  return '${_day(result.date)}の通知を$to送信できませんでした。$reason';
}
