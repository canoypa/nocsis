import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/core/member_link.dart';
import 'package:nocsis/components/slack_avatar.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/members.dart';
import 'package:nocsis/core/slack_account.dart';
import 'package:nocsis/core/slack_link.dart';
import 'package:nocsis/providers/slack.dart';

/// 生徒の Slack アカウントの欄。名前でもメンバー ID でも入れられる。
/// 一覧を読めるときは名前や ID で候補を出し、読めないときは入れた ID をそのまま使う。
/// 空にすると、設定を外す
/// 今の設定を入れた状態で始めるため、設定と一覧を読めてから作る
class SlackAccountField extends ConsumerWidget {
  final String groupId;

  /// 追加のときは null
  final Member? member;

  final ValueChanged<MemberLinkEdit> onChanged;

  const SlackAccountField({
    super.key,
    required this.groupId,
    required this.member,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final links = ref.watch(slackLinksProvider(groupId)).value;
    // 一覧を読めなかったときは、一覧を読めないトークンと同じく ID で入れてもらう
    final slackMembers = ref.watch(slackMembersProvider(groupId));
    if (links == null || !(slackMembers.hasValue || slackMembers.hasError)) {
      return const SizedBox.shrink();
    }

    return _SlackAccountInput(
      groupId: groupId,
      member: member,
      onChanged: onChanged,
    );
  }
}

class _SlackAccountInput extends ConsumerStatefulWidget {
  final String groupId;
  final Member? member;
  final ValueChanged<MemberLinkEdit> onChanged;

  const _SlackAccountInput({
    required this.groupId,
    required this.member,
    required this.onChanged,
  });

  @override
  ConsumerState<_SlackAccountInput> createState() => _SlackAccountFieldState();
}

/// 候補の1人
typedef _Candidate = ({
  String slackUserId,
  String? image,
  String label,
  String realName,
});

class _SlackAccountFieldState extends ConsumerState<_SlackAccountInput> {
  final _focus = FocusNode();
  late final TextEditingController _text;

  /// 開いたときに設定してあるアカウント
  late final String? _initial;

  /// 今選んでいるアカウント
  String? _selected;

  @override
  void initState() {
    super.initState();
    _initial = ref
        .read(slackLinksProvider(widget.groupId))
        .value
        ?.where((link) => link.memberId == widget.member?.id)
        .firstOrNull
        ?.slackUserId;
    _selected = _initial;
    _text = TextEditingController(
      text: _initial == null ? '' : _candidateOf(_initial).label,
    );
  }

  @override
  void dispose() {
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  List<SlackMember> get _slackMembers =>
      ref.read(slackMembersProvider(widget.groupId)).value?.items ?? const [];

  _Candidate _candidateOf(String slackUserId) => _candidateFrom(
    slackUserId,
    _slackMembers.where((m) => m.slackUserId == slackUserId).firstOrNull,
  );

  _Candidate _candidateFrom(String slackUserId, SlackMember? m) {
    return (
      slackUserId: slackUserId,
      image: m?.image,
      label: m == null ? slackUserId : slackHandle(m),
      realName: m?.realName ?? '',
    );
  }

  /// ほかの生徒に設定してあるアカウントと、その生徒の名前
  Map<String, String> _takenBy() => slackLinkOwners(
    ref.read(membersProvider(widget.groupId)).value ?? const [],
    ref.read(slackLinksProvider(widget.groupId)).value ?? const [],
    except: widget.member?.id,
  );

  Iterable<_Candidate> _candidates(String input) {
    final query = input.trim();
    // 候補は @表示名で出すので、@ から打っても探せるようにする
    final lower = (query.startsWith('@') ? query.substring(1) : query)
        .toLowerCase();
    final found = [
      for (final m in _slackMembers)
        if (query.isEmpty ||
            m.slackUserId == query ||
            m.displayName.toLowerCase().contains(lower) ||
            m.realName.toLowerCase().contains(lower))
          _candidateFrom(m.slackUserId, m),
    ];
    // 一覧にない ID も、形が合えばそのまま候補にする
    if (isSlackUserId(query) && !found.any((c) => c.slackUserId == query)) {
      return [_candidateOf(query), ...found];
    }
    return found;
  }

  void _report() {
    final selected = _selected;
    final empty = _text.text.trim().isEmpty;
    final valid =
        (empty || selected != null) &&
        (selected == null || !_takenBy().containsKey(selected));
    final target = empty ? null : selected;
    widget.onChanged(
      MemberLinkEdit(
        valid: valid,
        save: !valid || target == _initial
            ? null
            : (memberId) => _save(memberId, target),
      ),
    );
  }

  Future<bool> _save(String memberId, String? slackUserId) async {
    // 保存を待つ間にダイアログを閉じても読み直せるよう、ref でなく container を使う
    final container = ProviderScope.containerOf(context, listen: false);
    final succeeded = await saveSlackLink(
      await container.read(apiClientProvider.future),
      groupId: widget.groupId,
      memberId: memberId,
      slackUserId: slackUserId,
    );
    container.invalidate(slackLinksProvider(widget.groupId));
    return succeeded;
  }

  void _onTextChanged(String value) {
    setState(() {
      final text = value.trim();
      // 選んだ人の表示のままなら選んだまま。同じ表示名の人が複数いても、選んだ人のまま
      if (_selected != null && text == _candidateOf(_selected!).label) return;
      // 候補の表示と同じ文字や ID を打ったときも、1人に決まればその人を選ぶ。
      // 決まらなければ選ばず、候補から選んでもらう
      _selected = switch (resolveSlackAccount(_slackMembers, text)) {
        SlackAccountFound(:final slackUserId) => slackUserId,
        _ => null,
      };
    });
    _report();
  }

  void _onSelected(_Candidate candidate) {
    setState(() => _selected = candidate.slackUserId);
    _report();
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selected;
    final takenBy = _takenBy();
    final error = selected != null && takenBy.containsKey(selected)
        ? '${takenBy[selected]}さんに設定済みです。'
        : null;

    return RawAutocomplete<_Candidate>(
      textEditingController: _text,
      focusNode: _focus,
      displayStringForOption: (c) => c.label,
      // 候補を出すのは、入力から人が決まっていないときだけ。選んだ人の表示や、一覧にない ID のままなら出さない。
      // 入力が変わった直後に呼ばれ、_selected はまだ前のままなので、入力だけから決める
      optionsBuilder: (value) {
        final text = value.text.trim();
        // 1人に決まる入力 (候補の表示どおりの名前か、一覧にない ID) なら出さない。
        // 一覧にいる人の ID なら、誰か分かるよう候補に出す
        final decided = switch (resolveSlackAccount(_slackMembers, text)) {
          SlackAccountFound(:final slackUserId) =>
            slackUserId != text ||
                !_slackMembers.any((m) => m.slackUserId == text),
          _ => false,
        };
        return decided ? const [] : _candidates(text);
      },
      onSelected: _onSelected,
      fieldViewBuilder: (context, controller, focusNode, onSubmitted) =>
          TextField(
            controller: controller,
            focusNode: focusNode,
            onChanged: _onTextChanged,
            onSubmitted: (_) => onSubmitted(),
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              labelText: 'Slack アカウント',
              hintText: '名前かメンバー ID',
              errorText: error,
              prefixIcon: selected == null
                  ? const Icon(Symbols.search)
                  : Padding(
                      padding: const EdgeInsets.all(12),
                      child: SlackAvatar(
                        image: _candidateOf(selected).image,
                        size: 24,
                      ),
                    ),
              suffixIcon: controller.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: '消す',
                      onPressed: () {
                        controller.clear();
                        _onTextChanged('');
                      },
                      icon: const Icon(Symbols.close),
                    ),
            ),
          ),
      optionsViewBuilder: (context, onSelected, options) => _Options(
        options: options.toList(),
        takenBy: takenBy,
        onSelected: onSelected,
      ),
    );
  }
}

/// 欄の下に出す候補。ほかの生徒に設定してある人は、その生徒の名前を添えて選べなくする
class _Options extends StatelessWidget {
  final List<_Candidate> options;
  final Map<String, String> takenBy;
  final ValueChanged<_Candidate> onSelected;

  const _Options({
    required this.options,
    required this.takenBy,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topLeft,
      child: Material(
        elevation: 3,
        borderRadius: BorderRadius.circular(4),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 280),
          child: ListView(
            padding: const EdgeInsets.symmetric(vertical: 8),
            shrinkWrap: true,
            children: [
              for (final c in options)
                ListTile(
                  enabled: !takenBy.containsKey(c.slackUserId),
                  leading: SlackAvatar(image: c.image),
                  title: Text(c.label),
                  subtitle: switch ([
                    if (c.realName.isNotEmpty) c.realName,
                    if (takenBy[c.slackUserId] case final name?) '$nameさんに設定済み',
                  ].join('・')) {
                    '' => null,
                    final text => Text(text),
                  },
                  onTap: () => onSelected(c),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
