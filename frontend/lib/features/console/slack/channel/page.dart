import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/notice_text.dart';
import 'package:nocsis/components/page_body.dart';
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
  /// 欄に出ているチャンネル名。選んだチャンネルは、この文字から決める
  final _channelName = TextEditingController();
  final _id = TextEditingController();
  bool _filled = false;
  bool _submitting = false;

  @override
  void dispose() {
    _id.dispose();
    _channelName.dispose();
    super.dispose();
  }

  void _back(String groupId) => leaveToParent(
    context,
    goParent: () => ConsoleSlackPageRoute(groupId).go(context),
  );

  Future<void> _save(String groupId, String channelId) async {
    if (_submitting) return;
    setState(() => _submitting = true);

    // 返事を待つ間に画面を離れても、設定は読み直し、失敗は SnackBar で知らせる。
    // 選んだ値が悪いのではないので、欄のエラーにはしない
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final succeeded = await updateSlackSettings(
      container,
      groupId,
      GroupPatchJson(slackEventChannelId: channelId),
    );
    // 離れ始めた画面もしばらく mounted のままなので、mounted では見分けない
    final here =
        mounted &&
        (ModalRoute.of(context)?.isCurrent ?? false) &&
        !isLeavingToParent(context);
    if (!succeeded) {
      messenger.showSnackBar(
        const SnackBar(content: Text('送り先のチャンネルを保存できませんでした。')),
      );
      if (here) setState(() => _submitting = false);
      return;
    }
    if (here) _back(groupId);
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
      // 一覧を読めなくても、ID を入れれば送り先を変えられる
      AsyncValue(hasError: true, hasValue: false) => false,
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
      child: PageBody(
        title: '送り先のチャンネル',
        description: 'イベントの通知を送るチャンネルを指定してください。',
        children: [
          switch (readable) {
            _
                when (group.hasError && !group.hasValue) ||
                    (integration.hasError && !integration.hasValue) =>
              const NoticeText('Slack の設定を読み込めませんでした。'),
            true => _ChannelList(
              groupId: groupId,
              saved: saved,
              name: _channelName,
              submitting: _submitting,
              onSubmit: (id) => _save(groupId, id),
            ),
            false when saved != null => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 16,
              children: [
                if (channels case AsyncValue(hasError: true, hasValue: false))
                  const NoticeText('チャンネルの一覧を読み込めませんでした。'),
                _ChannelIdForm(
                  id: _id,
                  submitting: _submitting,
                  canSubmit:
                      _id.text.trim().isNotEmpty && _id.text.trim() != saved,
                  onChanged: () => setState(() {}),
                  onSubmit: () => _save(groupId, _id.text.trim()),
                ),
              ],
            ),
            _ => const _Loading(),
          },
        ],
      ),
    );
  }
}

/// 一覧から選ぶか ID を入れるかは、連携の権限を読むまで分からないので、欄の形だけ出す
class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 16,
      children: [
        Skeleton(child: SkeletonBlock(width: double.infinity, height: 56)),
        FilledButton(onPressed: null, child: Text('保存')),
      ],
    );
  }
}

/// 公開チャンネルの一覧から選んで保存する
class _ChannelList extends ConsumerStatefulWidget {
  final String groupId;

  /// 今の送り先。読み込むまでは null
  final String? saved;

  /// 欄に出ているチャンネル名
  final TextEditingController name;
  final bool submitting;
  final ValueChanged<String> onSubmit;

  const _ChannelList({
    required this.groupId,
    required this.saved,
    required this.name,
    required this.submitting,
    required this.onSubmit,
  });

  @override
  ConsumerState<_ChannelList> createState() => _ChannelListState();
}

class _ChannelListState extends ConsumerState<_ChannelList> {
  bool _filled = false;
  final _menu = MenuController();

  @override
  Widget build(BuildContext context) {
    final channels = ref.watch(slackChannelsProvider(widget.groupId));
    final saved = widget.saved;
    final name = widget.name;
    final submitting = widget.submitting;
    final items = channels.value?.items;
    if (items == null || saved == null) return const _Loading();
    // 今の送り先を欄に出しておく。DropdownMenu の initialSelection に任せると、組み立ての途中で
    // 欄の文字が変わり、それを聞いている下の組み立てと食い違う
    if (!_filled) {
      _filled = true;
      name.text = items.where((c) => c.id == saved).firstOrNull?.name ?? '';
    }

    final entries = [
      for (final channel in items)
        DropdownMenuEntry(value: channel.id, label: channel.name),
    ];

    return ListenableBuilder(
      listenable: name,
      builder: (context, _) {
        // 選んだ値を別に持つと、欄の文字を消したり書き換えたりしたときに、見えている欄と食い違う
        final current = items
            .where((c) => c.name == name.text.trim())
            .firstOrNull;
        // chat:write だけでは、Slack app が入っていないチャンネルに送れない
        final notJoined = current != null && !current.isMember;
        final canSubmit =
            !submitting && current != null && current.id != saved && !notJoined;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 16,
          children: [
            // Web では欄の外を指で押すと欄から入力が外れる。候補も欄の外に数えられ、候補に触れた
            // ところでキーボードが閉じて画面の高さが変わり、メニューが閉じて選べない
            Actions(
              actions: {
                EditableTextTapOutsideIntent: _KeepFocusWhileMenuOpen(_menu),
              },
              child: DropdownMenu<String>(
                menuController: _menu,
                controller: name,
                expandedInsets: EdgeInsets.zero,
                label: const Text('チャンネル'),
                leadingIcon: const Icon(Symbols.tag),
                trailingIcon: const Icon(Symbols.arrow_drop_down),
                selectedTrailingIcon: const Icon(Symbols.arrow_drop_up),
                enabled: !submitting,
                enableFilter: true,
                // 既定ではスマホで欄に入れず、打って絞り込めない
                requestFocusOnTap: true,
                errorText: notJoined ? 'チャンネルに Slack app の追加が必要です。' : null,
                // 文字が変わるたびに作り直すと、候補のボタンが作り直され、押している途中のタップが消える
                dropdownMenuEntries: entries,
              ),
            ),
            FilledButton(
              onPressed: canSubmit ? () => widget.onSubmit(current.id) : null,
              child: const Text('保存'),
            ),
          ],
        );
      },
    );
  }
}

/// チャンネルの一覧を読めないときに、ID を入れる
class _ChannelIdForm extends StatelessWidget {
  final TextEditingController id;
  final bool submitting;
  final bool canSubmit;
  final VoidCallback onChanged;
  final VoidCallback onSubmit;

  const _ChannelIdForm({
    required this.id,
    required this.submitting,
    required this.canSubmit,
    required this.onChanged,
    required this.onSubmit,
  });

  @override
  Widget build(BuildContext context) {
    final submittable = canSubmit && !submitting;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 16,
      children: [
        TextField(
          controller: id,
          enabled: !submitting,
          autofocus: true,
          onChanged: (_) => onChanged(),
          onSubmitted: (_) => submittable ? onSubmit() : null,
          decoration: const InputDecoration(labelText: 'チャンネル ID'),
        ),
        FilledButton(
          onPressed: submittable ? onSubmit : null,
          child: const Text('保存'),
        ),
      ],
    );
  }
}

/// メニューが開いている間は、欄の外を押しても欄から入力を外さない。閉じていれば Flutter の既定に任せる
class _KeepFocusWhileMenuOpen
    extends ContextAction<EditableTextTapOutsideIntent> {
  final MenuController menu;

  _KeepFocusWhileMenuOpen(this.menu);

  @override
  Object? invoke(EditableTextTapOutsideIntent intent, [BuildContext? context]) {
    if (menu.isOpen) return null;
    return callingAction?.invoke(intent);
  }
}
