import 'package:nocsis/core/unexpected_failure.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/notice_text.dart';
import 'package:nocsis/components/page_body.dart';
import 'package:nocsis/components/problem_notice.dart';
import 'package:nocsis/core/page_operation.dart';
import 'package:nocsis/providers/group.dart';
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
              const NoticeText(unexpectedProblemMessage)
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
  final _prefectureMenu = MenuController();

  /// 欄に出ている都道府県。入っていれば市区町村をその都道府県で絞り、空なら全国から選べる
  String? _prefecture;
  Municipality? _selected;
  bool _filled = false;
  bool _submitting = false;

  /// いま保存されているとわかっている市区町村のコード。保存したら、取り直すのを待たずにそのコードにする
  String? _savedCode;

  /// 保存してから、まだ選び直していない
  bool _justSaved = false;

  /// 読み込んだときに一度だけ作る。DropdownMenu は別の List を受け取ると候補のボタンを作り直し、
  /// 押している間に組み立て直されると、押していた候補が選ばれない
  List<DropdownMenuEntry<String>> _prefectureEntries = const [];
  late Set<Municipality> _sameNamed;

  @override
  void initState() {
    super.initState();
    _prefectureText.addListener(_onPrefectureTextChange);
    _fill();
  }

  @override
  void didUpdateWidget(_WeatherPointForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    final group = widget.group;
    if (group != null && !identical(group, oldWidget.group)) {
      _savedCode = group.weatherPoint.municipality.code;
      if (_selected?.code != _savedCode) _justSaved = false;
    }
    _fill();
  }

  /// 両方を読み終えたときに一度だけ、保存されている地点を欄に入れる
  void _fill() {
    final group = widget.group;
    final municipalities = widget.municipalities;
    if (_filled || group == null || municipalities == null) return;
    _filled = true;

    _prefectureEntries = [
      for (final prefecture in {for (final m in municipalities) m.prefecture})
        DropdownMenuEntry(value: prefecture, label: prefecture),
    ];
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
    return _prefecture == null
        ? municipalities
        : municipalities.where((m) => m.prefecture == _prefecture).toList();
  }

  void _selectPrefecture(String? prefecture) {
    // 何にも合わない文字で Enter を押すと null が来る。選んだことにはしない
    if (prefecture == null) return;
    setState(() {
      _prefecture = prefecture;
      if (_selected != null && _selected!.prefecture != prefecture) {
        _clearMunicipality();
      }
    });
  }

  /// 都道府県を消したら、その都道府県から選んだ市区町村も消し、全国から選べるようにする
  void _onPrefectureTextChange() {
    if (_prefectureText.text.isNotEmpty || _prefecture == null) return;
    setState(() {
      _prefecture = null;
      _clearMunicipality();
    });
  }

  void _clearMunicipality() {
    _justSaved = false;
    _selected = null;
    _municipalityText.clear();
  }

  void _selectMunicipality(Municipality? municipality) {
    setState(() {
      _justSaved = false;
      _selected = municipality;
      if (municipality != null) {
        _prefecture = municipality.prefecture;
        _prefectureText.text = municipality.prefecture;
      }
    });
  }

  Future<void> _submit() async {
    final groupId = widget.group!.id;
    final code = _selected!.code;
    setState(() => _submitting = true);
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context, listen: false);

    final succeeded = await runPageOperation(
      context,
      () => _saveWeatherPoint(ref, groupId, code),
    );
    container.invalidate(groupProvider(groupId));
    if (succeeded) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('天気の地点を保存しました。')));
    }
    if (!mounted) return;
    setState(() {
      _submitting = false;
      if (succeeded) {
        _savedCode = code;
        _justSaved = true;
      }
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
          child: Actions(
            actions: {
              EditableTextTapOutsideIntent: _KeepFocusWhileMenuOpen(
                _prefectureMenu,
              ),
            },
            child: DropdownMenu<String>(
              menuController: _prefectureMenu,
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
              dropdownMenuEntries: _prefectureEntries,
            ),
          ),
        ),
        _SelectAllOnFocus(
          controller: _municipalityText,
          child: MunicipalityField(
            controller: _municipalityText,
            candidates: _candidates,
            sameNamed: _prefecture != null || !_loaded ? const {} : _sameNamed,
            selected: _selected,
            enabled: enabled,
            onSelected: _selectMunicipality,
          ),
        ),
        FilledButton(
          onPressed: _canSubmit ? _submit : null,
          // 自動で消える SnackBar だけでは見えにくい人にも届くよう、押した所でも知らせる
          child: Text(_justSaved ? '保存しました' : '保存'),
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
  final Widget child;

  const _SelectAllOnFocus({required this.controller, required this.child});

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (focused) {
        if (!focused) return;
        controller.selection = TextSelection(
          baseOffset: 0,
          extentOffset: controller.text.length,
        );
      },
      child: child,
    );
  }
}

/// メニューが開いている間は、欄の外を押しても欄から外さない。メニューの候補は欄の外にあり、
/// Web では押した時点で欄から外れる。スマホではキーボードが閉じて画面の高さが変わり、
/// メニューが閉じて押した候補が選ばれない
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

/// 天気の地点を保存する。保存できたかを返す
Future<bool> _saveWeatherPoint(
  WidgetRef ref,
  String groupId,
  String code,
) async {
  try {
    final client = await ref.read(apiClientProvider.future);
    final response = await client.apiV1GroupsIdPatch(
      id: groupId,
      body: GroupPatchJson(weatherMunicipalityCode: code),
    );
    return succeededOrReport(response);
  } catch (error, stack) {
    reportUnexpected(error, stack);
    return false;
  }
}
