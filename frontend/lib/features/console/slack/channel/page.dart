import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/notice_text.dart';
import 'package:nocsis/components/page_body.dart';
import 'package:nocsis/components/segmented_list.dart';
import 'package:nocsis/components/skeleton.dart';
import 'package:nocsis/components/subpage_scaffold.dart';
import 'package:nocsis/core/in_app_navigation.dart';
import 'package:nocsis/features/console/slack/slack_channels_provider.dart';
import 'package:nocsis/features/console/slack/slack_integration_provider.dart';
import 'package:nocsis/features/console/slack/update_group.dart';
import 'package:nocsis/generated/api_client/api.swagger.dart';
import 'package:nocsis/providers/current_group_id.dart';
import 'package:nocsis/providers/group.dart';
import 'package:nocsis/routes/router.dart';
import 'package:riverpod_annotation/experimental/scope.dart';

/// イベントの通知の送り先を変える。チャンネルの一覧を読めれば選び、読めなければ ID を入れる
@Dependencies([currentGroupId])
class SlackChannelPage extends ConsumerStatefulWidget {
  const SlackChannelPage({super.key});

  @override
  ConsumerState<SlackChannelPage> createState() => _SlackChannelPageState();
}

class _SlackChannelPageState extends ConsumerState<SlackChannelPage> {
  final _query = TextEditingController();
  final _id = TextEditingController();
  bool _filled = false;
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _query.dispose();
    _id.dispose();
    super.dispose();
  }

  void _back(String groupId) => leaveToParent(
    context,
    goParent: () => ConsoleSlackPageRoute(groupId).go(context),
  );

  Future<void> _save(String groupId, String channelId) async {
    if (_submitting) return;
    setState(() {
      _submitting = true;
      _error = null;
    });

    // 返事を待つ間に画面を離れても、設定は読み直し、失敗は SnackBar で知らせる
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final succeeded = await updateSlackSettings(
      container,
      groupId,
      GroupPatchJson(slackEventChannelId: channelId),
    );
    // 離れ始めた画面もしばらく mounted のままなので、mounted では見分けない
    if (!mounted ||
        !(ModalRoute.of(context)?.isCurrent ?? false) ||
        isLeavingToParent(context)) {
      if (!succeeded) {
        messenger.showSnackBar(
          const SnackBar(content: Text('送り先のチャンネルを保存できませんでした。')),
        );
      }
      return;
    }

    if (succeeded) {
      _back(groupId);
      return;
    }
    setState(() {
      _submitting = false;
      _error = '保存できませんでした。';
    });
  }

  @override
  Widget build(BuildContext context) {
    final groupId = ref.watch(currentGroupIdProvider);
    final group = ref.watch(groupProvider(groupId));
    final integration = ref.watch(slackIntegrationProvider(groupId));
    // channels:read が無いか、あっても一覧を読めなければ、ID を入れてもらう
    final channelsRead = switch (integration) {
      AsyncValue(:final value?) => value.check?.scopes?.channelsRead ?? false,
      _ => null,
    };
    final channels = channelsRead == true
        ? ref.watch(slackChannelsProvider(groupId))
        : null;
    final readable = switch (channels) {
      null => channelsRead,
      // 一覧を読めなかったことは、一覧の場所で知らせる
      AsyncValue(hasError: true, hasValue: false) => true,
      AsyncValue(:final value?) => value.listable,
      _ => null,
    };
    final saved = group.value?.slackEventChannelId;
    if (saved != null && !_filled) {
      _id.text = saved;
      _filled = true;
    }

    return SubpageScaffold(
      onBack: () => _back(groupId),
      child: switch (readable) {
        _
            when (group.hasError && !group.hasValue) ||
                (integration.hasError && !integration.hasValue) =>
          const PageBody(
            title: '送り先のチャンネル',
            children: [NoticeText('Slack の設定を読み込めませんでした。')],
          ),
        true => _ChannelList(
          groupId: groupId,
          saved: saved,
          query: _query,
          submitting: _submitting,
          error: _error,
          onSelected: (id) => _save(groupId, id),
        ),
        _ => _ChannelIdForm(
          id: _id,
          loading: readable == null || saved == null,
          submitting: _submitting,
          error: _error,
          canSubmit:
              saved != null &&
              _id.text.trim().isNotEmpty &&
              _id.text.trim() != saved,
          onChanged: () => setState(() => _error = null),
          onSubmit: () => _save(groupId, _id.text.trim()),
        ),
      },
    );
  }
}

/// 公開チャンネルの一覧から選ぶ。選んだらすぐ保存して戻る
class _ChannelList extends ConsumerWidget {
  final String groupId;

  /// 今の送り先。読み込むまでは null
  final String? saved;
  final TextEditingController query;
  final bool submitting;
  final String? error;
  final ValueChanged<String> onSelected;

  const _ChannelList({
    required this.groupId,
    required this.saved,
    required this.query,
    required this.submitting,
    required this.error,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final channels = ref.watch(slackChannelsProvider(groupId));
    final error = this.error;

    return PageBody(
      title: '送り先のチャンネル',
      description: 'イベントの通知を送るチャンネルを選んでください。',
      children: [
        ListenableBuilder(
          listenable: query,
          builder: (context, _) {
            final keyword = query.text.trim().toLowerCase();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 16,
              children: [
                TextField(
                  controller: query,
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Symbols.search),
                    hintText: 'チャンネルを検索',
                  ),
                ),
                if (error != null)
                  Text(
                    error,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                switch (channels) {
                  AsyncValue(hasError: true, hasValue: false) =>
                    const NoticeText('チャンネルの一覧を読み込めませんでした。'),
                  AsyncValue(:final value?) when saved != null => () {
                    final matched = [
                      for (final channel in value.items)
                        if (channel.name.toLowerCase().contains(keyword))
                          channel,
                    ];
                    if (matched.isEmpty) {
                      return const NoticeText('一致するチャンネルはありません。');
                    }
                    return RadioGroup<String>(
                      groupValue: saved,
                      onChanged: (id) {
                        if (id != null && id != saved && !submitting) {
                          onSelected(id);
                        }
                      },
                      child: SegmentedList(
                        children: [
                          for (final channel in matched)
                            RadioListTile<String>(
                              value: channel.id,
                              enabled: !submitting,
                              title: Text('# ${channel.name}'),
                              // 公開チャンネルでも、ボットが参加していないと chat:write では送れない
                              subtitle: channel.isMember
                                  ? null
                                  : const Text('ボットの追加が必要です。'),
                            ),
                        ],
                      ),
                    );
                  }(),
                  _ => Skeleton(
                    child: SegmentedList(
                      children: [
                        for (final width in [96.0, 64.0, 120.0])
                          ListTile(
                            leading: SkeletonBlock(
                              width: 20,
                              height: 20,
                              radius: 10,
                            ),
                            title: Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: SkeletonBlock(width: width),
                            ),
                          ),
                      ],
                    ),
                  ),
                },
              ],
            );
          },
        ),
      ],
    );
  }
}

/// チャンネルの一覧を読めないときに、ID を入れる
class _ChannelIdForm extends StatelessWidget {
  final TextEditingController id;
  final bool loading;
  final bool submitting;
  final String? error;
  final bool canSubmit;
  final VoidCallback onChanged;
  final VoidCallback onSubmit;

  const _ChannelIdForm({
    required this.id,
    required this.loading,
    required this.submitting,
    required this.error,
    required this.canSubmit,
    required this.onChanged,
    required this.onSubmit,
  });

  @override
  Widget build(BuildContext context) {
    final submittable = canSubmit && !loading && !submitting;
    return PageBody(
      title: '送り先のチャンネル ID',
      description: 'Slack でチャンネル名を押して開く詳細の、一番下にあるチャンネル ID を入力してください。',
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 16,
          children: [
            TextField(
              controller: id,
              enabled: !loading && !submitting,
              autofocus: true,
              onChanged: (_) => onChanged(),
              onSubmitted: (_) => submittable ? onSubmit() : null,
              decoration: InputDecoration(
                labelText: 'チャンネル ID',
                errorText: error,
              ),
            ),
            FilledButton(
              onPressed: submittable ? onSubmit : null,
              child: const Text('保存'),
            ),
          ],
        ),
      ],
    );
  }
}
