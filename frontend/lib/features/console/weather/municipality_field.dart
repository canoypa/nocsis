import 'dart:math';

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/generated/api_client/api.models.swagger.dart';

const _optionsMaxHeight = 320.0;

/// 候補を2行出せる高さ
const _optionsMinHeight = 112.0;

/// 欄と候補、候補と画面の端の間
const _optionsGap = 8.0;

/// 市区町村を打って絞り込み、候補から選ぶ欄。
/// 候補から選んだときだけ [onSelected] に市区町村が渡り、選んだ名前と違う文字にしたら null が渡る。
///
/// RawAutocomplete は欄の文字が変わったときにしか候補を作り直さず、都道府県で候補が変わっても、
/// 選んだ後に欄へ戻っても前の候補のままになる。そのため候補は build のたびに今の状態から作る。
/// DropdownMenu は全部の行を先に作るため、1,747 件では打つたびに 1 秒以上止まる
class MunicipalityField extends StatefulWidget {
  final TextEditingController controller;

  /// 候補に出す市区町村。都道府県で絞ったものを渡す
  final List<Municipality> candidates;

  /// 同じ名前のものがある市区町村。候補に都道府県を添えて見分ける
  final Set<Municipality> sameNamed;

  final Municipality? selected;
  final bool enabled;
  final String? errorText;
  final ValueChanged<Municipality?> onSelected;

  const MunicipalityField({
    super.key,
    required this.controller,
    required this.candidates,
    required this.sameNamed,
    required this.selected,
    required this.enabled,
    required this.errorText,
    required this.onSelected,
  });

  @override
  State<MunicipalityField> createState() => _MunicipalityFieldState();
}

class _MunicipalityFieldState extends State<MunicipalityField> {
  final _focusNode = FocusNode();
  final _overlay = OverlayPortalController();
  final _link = LayerLink();

  /// 矢印キーで動かした行。null のあいだは、選んでいる市区町村の行か先頭の行
  int? _highlighted;

  /// 選んでいる行を見えるところまで送りたいときに増やす
  int _reveal = 0;

  /// 選んだ・Esc で閉じたあと、打つか欄を押し直すまで候補を閉じておく
  bool _closed = false;
  late String _lastText;
  late bool _lastComposing;

  @override
  void initState() {
    super.initState();
    _lastText = widget.controller.text;
    _lastComposing = widget.controller.value.composing.isValid;
    _focusNode.addListener(_onFocusChange);
    widget.controller.addListener(_onTextChange);
    _overlay.show();
  }

  @override
  void didUpdateWidget(MunicipalityField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onTextChange);
      widget.controller.addListener(_onTextChange);
    }
  }

  @override
  void dispose() {
    _focusNode.dispose();
    widget.controller.removeListener(_onTextChange);
    super.dispose();
  }

  void _onFocusChange() => _reopen();

  void _onTextChange() {
    final value = widget.controller.value;
    // カーソルや範囲選択の動きでは開き直さない
    if (value.text == _lastText) {
      // IME の確定は文字を変えずに変換中の範囲だけを外す。作り直して矢印キーと Enter を候補に戻す
      if (value.composing.isValid != _lastComposing) {
        setState(() => _lastComposing = value.composing.isValid);
      }
      return;
    }
    _lastText = value.text;
    _lastComposing = value.composing.isValid;
    _reopen();
  }

  void _reopen() => setState(() {
    _closed = false;
    _highlighted = null;
    _reveal++;
  });

  void _close() => setState(() => _closed = true);

  List<Municipality> get _options {
    final text = widget.controller.text;
    // 選んだままの欄を開いたときは、選び直せるように全部を出す
    if (text == widget.selected?.name) return widget.candidates;
    return widget.candidates.where((m) => m.name.contains(text)).toList();
  }

  void _select(Municipality municipality) {
    _lastText = municipality.name;
    _lastComposing = false;
    widget.controller.value = TextEditingValue(
      text: municipality.name,
      selection: TextSelection.collapsed(offset: municipality.name.length),
    );
    setState(() => _closed = true);
    widget.onSelected(municipality);
  }

  void _moveHighlight(int from, int delta, int length) => setState(() {
    _highlighted = (from + delta) % length;
    _reveal++;
  });

  /// 欄の下に候補を2行出せなければ、広いほうの上に開く。開いた側の画面の端またはキーボードまでに収める
  ({bool above, double height}) _optionsPlacement() {
    const fallback = (above: false, height: _optionsMaxHeight);
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return fallback;
    final top = box.localToGlobal(Offset.zero).dy;
    final bottom = top + box.size.height;
    // Scaffold の中ではキーボードの高さが消されているので、画面そのものから読む
    final view = MediaQueryData.fromView(View.of(context));
    final below =
        view.size.height - view.viewInsets.bottom - bottom - _optionsGap;
    final above = top - view.padding.top - _optionsGap;
    final up = below < _optionsMinHeight && above > below;
    return (
      above: up,
      height: (up ? above : below).clamp(0, _optionsMaxHeight).toDouble(),
    );
  }

  String _label(Municipality municipality) =>
      widget.sameNamed.contains(municipality)
      ? '${municipality.name} (${municipality.prefecture})'
      : municipality.name;

  @override
  Widget build(BuildContext context) {
    final options = _options;
    final open = _focusNode.hasFocus && !_closed && options.isNotEmpty;
    // 選んだ後に欄へ戻ったときは、選んでいる行に合わせる。Enter でほかの行に変わらない
    final highlighted = options.isEmpty
        ? 0
        : (_highlighted ??
                  max(0, options.indexWhere((m) => m == widget.selected)))
              .clamp(0, options.length - 1);
    // IME で変換している間の矢印キーと Enter は、変換の操作に使う
    final composing = widget.controller.value.composing.isValid;

    return LayoutBuilder(
      builder: (context, constraints) => OverlayPortal(
        controller: _overlay,
        overlayChildBuilder: (context) {
          if (!open) return const SizedBox.shrink();
          final placement = _optionsPlacement();
          return CompositedTransformFollower(
            link: _link,
            targetAnchor: placement.above
                ? Alignment.topLeft
                : Alignment.bottomLeft,
            followerAnchor: placement.above
                ? Alignment.bottomLeft
                : Alignment.topLeft,
            showWhenUnlinked: false,
            child: Align(
              alignment: placement.above
                  ? AlignmentDirectional.bottomStart
                  : AlignmentDirectional.topStart,
              child: TextFieldTapRegion(
                child: _Options(
                  width: constraints.maxWidth,
                  maxHeight: placement.height,
                  options: options,
                  highlighted: highlighted,
                  reveal: _reveal,
                  label: _label,
                  onSelected: _select,
                ),
              ),
            ),
          );
        },
        child: CompositedTransformTarget(
          link: _link,
          child: CallbackShortcuts(
            bindings: {
              if (open && !composing) ...{
                const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                    _moveHighlight(highlighted, 1, options.length),
                const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                    _moveHighlight(highlighted, -1, options.length),
                const SingleActivator(LogicalKeyboardKey.escape): _close,
              } else if (!composing)
                const SingleActivator(LogicalKeyboardKey.arrowDown): _reopen,
            },
            child: TextField(
              controller: widget.controller,
              focusNode: _focusNode,
              enabled: widget.enabled,
              onTap: () {
                if (_closed) _reopen();
              },
              // スマホでは欄の外を押しても欄から外れず、候補が下の保存ボタンを覆ったままになる
              onTapOutside: (_) {
                _close();
                _focusNode.unfocus();
              },
              onChanged: (text) {
                if (text != widget.selected?.name) widget.onSelected(null);
              },
              onSubmitted: (_) {
                if (open && !composing) _select(options[highlighted]);
              },
              decoration: InputDecoration(
                labelText: '市区町村',
                errorText: widget.errorText,
                // DropdownMenu の右の印と同じ作り。並べたときに位置がそろう
                suffixIcon: Padding(
                  padding: const EdgeInsets.all(4),
                  child: IconButton(
                    isSelected: open,
                    icon: const Icon(Symbols.arrow_drop_down),
                    selectedIcon: const Icon(Symbols.arrow_drop_up),
                    onPressed: !widget.enabled
                        ? null
                        : () {
                            if (open) {
                              _close();
                            } else {
                              _focusNode.requestFocus();
                              _reopen();
                            }
                          },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// DropdownMenu のメニューと同じ見た目で、見えている行だけを作る
class _Options extends StatefulWidget {
  final double width;
  final double maxHeight;
  final List<Municipality> options;
  final int highlighted;

  /// 変わったら、highlighted の行を見えるところまで送る
  final int reveal;
  final String Function(Municipality) label;
  final ValueChanged<Municipality> onSelected;

  const _Options({
    required this.width,
    required this.maxHeight,
    required this.options,
    required this.highlighted,
    required this.reveal,
    required this.label,
    required this.onSelected,
  });

  @override
  State<_Options> createState() => _OptionsState();
}

class _OptionsState extends State<_Options> {
  static const _padding = 8.0;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _revealAfterLayout();
  }

  @override
  void didUpdateWidget(_Options oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reveal != widget.reveal) _revealAfterLayout();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// 作られていない遠くの行には ensureVisible が使えないので、行の高さから位置を出す。
  /// 行はどれも prototypeItem と同じ高さになる
  void _revealAfterLayout() {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final position = _scroll.position;
      final count = widget.options.length;
      final extent =
          (position.maxScrollExtent +
              position.viewportDimension -
              2 * _padding) /
          count;
      final top = _padding + widget.highlighted * extent;
      final bottom = top + extent;
      if (top < position.pixels) {
        _scroll.jumpTo(top - _padding);
      } else if (bottom > position.pixels + position.viewportDimension) {
        _scroll.jumpTo(bottom + _padding - position.viewportDimension);
      }
    });
  }

  Widget _row(Municipality option, {required bool highlighted}) {
    final colorScheme = Theme.of(context).colorScheme;
    return MenuItemButton(
      requestFocusOnHover: false,
      style: highlighted
          ? MenuItemButton.styleFrom(
              backgroundColor: colorScheme.onSurface.withValues(alpha: 0.1),
            )
          : null,
      onPressed: () => widget.onSelected(option),
      child: Text(widget.label(option)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final options = widget.options;

    return Material(
      color: Theme.of(context).colorScheme.surfaceContainer,
      elevation: 3,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: widget.width,
          minWidth: widget.width,
          maxHeight: widget.maxHeight,
        ),
        // 打っている欄からフォーカスを動かさない。動くと欄が外れて候補が閉じる
        child: ExcludeFocus(
          child: ListView.builder(
            controller: _scroll,
            padding: const EdgeInsets.symmetric(vertical: _padding),
            shrinkWrap: true,
            prototypeItem: _row(options.first, highlighted: false),
            itemCount: options.length,
            itemBuilder: (context, index) =>
                _row(options[index], highlighted: index == widget.highlighted),
          ),
        ),
      ),
    );
  }
}
