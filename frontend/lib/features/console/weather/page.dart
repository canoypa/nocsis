import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/notice_text.dart';
import 'package:nocsis/components/page_body.dart';
import 'package:nocsis/features/console/group/group_provider.dart';
import 'package:nocsis/features/console/weather/municipalities_provider.dart';
import 'package:nocsis/features/console/weather/municipality_field.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';
import 'package:nocsis/providers/api_client.dart';
import 'package:nocsis/providers/current_group_id.dart';
import 'package:riverpod_annotation/experimental/scope.dart';

@Dependencies([currentGroupId])
class ConsoleWeatherPage extends ConsumerWidget {
  const ConsoleWeatherPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groupId = ref.watch(currentGroupIdProvider);
    final group = ref.watch(groupProvider(groupId));
    final municipalities = ref.watch(municipalitiesProvider);

    return PageBody(
      title: '気象データ連携',
      description: '気象データの取得に関する設定を行えます。',
      children: [
        PageSection(
          title: '気象データを取得する地点',
          children: [
            if (group.hasError && !group.hasValue ||
                municipalities.hasError && !municipalities.hasValue)
              const NoticeText('天気の地点を読み込めませんでした。')
            else
              // グループを切り替えたら、前のグループの入力を残さない
              _WeatherPointForm(
                key: ValueKey(groupId),
                group: group.value,
                municipalities: municipalities.value,
              ),
          ],
        ),
      ],
    );
  }
}

class _WeatherPointForm extends ConsumerStatefulWidget {
  /// 読み込みが終わるまでは null
  final Group? group;
  final List<Municipality>? municipalities;

  const _WeatherPointForm({
    super.key,
    required this.group,
    required this.municipalities,
  });

  @override
  ConsumerState<_WeatherPointForm> createState() => _WeatherPointFormState();
}

class _WeatherPointFormState extends ConsumerState<_WeatherPointForm> {
  final _prefectureText = TextEditingController();
  final _municipalityText = TextEditingController();

  String? _prefecture;

  /// 都道府県を利用者がメニューで選んだか。選んだときだけ市区町村をその都道府県で絞る。
  /// 市区町村を選んで埋まった都道府県で絞ると、ほかの都道府県の市区町村を直に打てなくなる
  bool _prefectureChosen = false;
  Municipality? _selected;
  bool _filled = false;
  bool _submitting = false;
  String? _error;

  /// いま保存されているとわかっている市区町村のコード。保存したら、取り直すのを待たずにそのコードにする
  String? _savedCode;

  late List<String> _prefectures;
  late Set<Municipality> _sameNamed;

  @override
  void initState() {
    super.initState();
    _fill();
  }

  @override
  void didUpdateWidget(_WeatherPointForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    final group = widget.group;
    if (group != null && !identical(group, oldWidget.group)) {
      _savedCode = group.weatherPoint.municipality.code;
    }
    _fill();
  }

  /// 両方を読み終えたときに一度だけ、保存されている地点を欄に入れる
  void _fill() {
    final group = widget.group;
    final municipalities = widget.municipalities;
    if (_filled || group == null || municipalities == null) return;
    _filled = true;

    _prefectures = {for (final m in municipalities) m.prefecture}.toList();
    final counts = <String, int>{};
    for (final m in municipalities) {
      counts[m.name] = (counts[m.name] ?? 0) + 1;
    }
    _sameNamed = {
      for (final m in municipalities)
        if (counts[m.name]! > 1) m,
    };

    final saved = group.weatherPoint.municipality;
    _savedCode = saved.code;
    _selected = municipalities.where((m) => m.code == saved.code).firstOrNull;
    _prefecture = saved.prefecture;
    _prefectureText.text = saved.prefecture;
    _municipalityText.text = saved.name;
  }

  @override
  void dispose() {
    _prefectureText.dispose();
    _municipalityText.dispose();
    super.dispose();
  }

  bool get _loaded => widget.group != null && widget.municipalities != null;

  bool get _canSubmit =>
      _loaded &&
      !_submitting &&
      _selected != null &&
      _selected!.code != _savedCode;

  List<Municipality> get _candidates {
    final municipalities = widget.municipalities ?? const [];
    return !_prefectureChosen
        ? municipalities
        : municipalities.where((m) => m.prefecture == _prefecture).toList();
  }

  void _selectPrefecture(String? prefecture) {
    // 何にも合わない文字で Enter を押すと null が来る。離れたときと同じく、選んでいる市区町村は残す
    if (prefecture == null) return _restorePrefecture();
    setState(() {
      _prefecture = prefecture;
      _prefectureChosen = true;
      _error = null;
      if (_selected != null && _selected!.prefecture != prefecture) {
        _selected = null;
        _municipalityText.clear();
      }
    });
  }

  /// 都道府県の欄は打って絞り込めるが、メニューで選ばずに離れたら、打った文字を捨てて選んでいる都道府県に戻す。
  /// 消して離れたときは絞り込みをやめる
  void _restorePrefecture() {
    setState(() {
      if (_prefectureText.text.isEmpty) {
        _prefectureChosen = false;
        _prefecture = _selected?.prefecture;
      }
      _prefectureText.text = _prefecture ?? '';
    });
  }

  void _selectMunicipality(Municipality? municipality) {
    setState(() {
      _selected = municipality;
      _error = null;
      if (municipality != null) {
        _prefecture = municipality.prefecture;
        _prefectureChosen = false;
        _prefectureText.text = municipality.prefecture;
      }
    });
  }

  Future<void> _submit() async {
    final group = widget.group!;
    final selected = _selected!;
    setState(() {
      _submitting = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);

    bool succeeded;
    try {
      final client = await ref.read(apiClientProvider.future);
      final response = await client.apiV1GroupsIdPatch(
        id: group.id,
        body: GroupPatchJson(weatherMunicipalityCode: selected.code),
      );
      succeeded = response.isSuccessful;
    } catch (_) {
      succeeded = false;
    }
    if (!mounted) return;

    if (succeeded) {
      _savedCode = selected.code;
      ref.invalidate(groupProvider(group.id));
      messenger.showSnackBar(const SnackBar(content: Text('天気の地点を保存しました。')));
    }

    setState(() {
      _submitting = false;
      _error = succeeded ? null : '天気の地点を保存できませんでした。';
    });
  }

  @override
  Widget build(BuildContext context) {
    final enabled = _loaded && !_submitting;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 16,
      children: [
        _SelectAllOnFocus(
          controller: _prefectureText,
          onLeave: _restorePrefecture,
          child: DropdownMenu<String>(
            controller: _prefectureText,
            expandedInsets: EdgeInsets.zero,
            label: const Text('都道府県'),
            trailingIcon: const Icon(Symbols.arrow_drop_down),
            selectedTrailingIcon: const Icon(Symbols.arrow_drop_up),
            initialSelection: _prefecture,
            enabled: enabled,
            enableFilter: true,
            requestFocusOnTap: true,
            menuHeight: 320,
            onSelected: _selectPrefecture,
            dropdownMenuEntries: [
              if (_loaded)
                for (final prefecture in _prefectures)
                  DropdownMenuEntry(value: prefecture, label: prefecture),
            ],
          ),
        ),
        _SelectAllOnFocus(
          controller: _municipalityText,
          child: MunicipalityField(
            controller: _municipalityText,
            candidates: _candidates,
            sameNamed: _prefectureChosen || !_loaded ? const {} : _sameNamed,
            selected: _selected,
            enabled: enabled,
            errorText: _error,
            onSelected: _selectMunicipality,
          ),
        ),
        FilledButton(
          onPressed: _canSubmit ? _submit : null,
          child: const Text('保存'),
        ),
      ],
    );
  }
}

/// 欄に入ると文字を全部選び、打てば選んでいた名前と置き換わるようにする。
/// 選んだ名前の後ろに打った文字が続くと、どの候補にも当たらない。
/// DropdownMenu に focusNode を渡すと Web で押しても欄に入らないので、外から包んで見る
class _SelectAllOnFocus extends StatelessWidget {
  final TextEditingController controller;
  final VoidCallback? onLeave;
  final Widget child;

  const _SelectAllOnFocus({
    required this.controller,
    this.onLeave,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (focused) {
        if (!focused) {
          onLeave?.call();
          return;
        }
        controller.selection = TextSelection(
          baseOffset: 0,
          extentOffset: controller.text.length,
        );
      },
      child: child,
    );
  }
}
