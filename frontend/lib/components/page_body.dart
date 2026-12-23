import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/page_title.dart';
import 'package:nocsis/components/problem_notice.dart';

/// ページの見出しと説明、その下に並ぶ区画。区画どうしの間はここで決める
class PageBody extends StatefulWidget {
  /// アプリバーが画面の題を出しているときは null
  final String? title;
  final String? description;

  /// 説明のすぐ下に、区画に分けずに置くもの。説明が指す URL など
  final List<Widget> lead;

  /// 区画。ふつうは [PageSection]
  final List<Widget> children;

  /// 画面の外で続く操作の失敗。ふつうは [showProblem] で出す
  final String? problem;

  const PageBody({
    super.key,
    this.problem,
    this.title,
    this.description,
    this.lead = const [],
    required this.children,
  }) : assert(title != null || description == null, '説明は見出しの下にだけ出す');

  /// 入力欄と関係ない失敗を、[context] のページの見出しの直下に出し、そこへフォーカスを移す
  static void showProblem(
    BuildContext context, {
    String message = unexpectedProblemMessage,
  }) {
    if (context.mounted) _of(context)?._show(message);
  }

  /// 出している失敗を消す。操作をやり直すときに呼ぶ
  static void clearProblem(BuildContext context) {
    if (context.mounted) _of(context)?._clear();
  }

  /// [context] の上か下にあるページ。画面の State は、自分が組む PageBody より上にいる
  static _PageBodyState? _of(BuildContext context) {
    final above = context.findAncestorStateOfType<_PageBodyState>();
    if (above != null) return above;
    _PageBodyState? below;
    void visit(Element element) {
      if (below != null) return;
      if (element is StatefulElement && element.state is _PageBodyState) {
        below = element.state as _PageBodyState;
        return;
      }
      element.visitChildElements(visit);
    }

    context.visitChildElements(visit);
    return below;
  }

  @override
  State<PageBody> createState() => _PageBodyState();
}

class _PageBodyState extends State<PageBody> {
  final _problemFocus = FocusNode();

  /// 失敗を出したら、見出しも一緒に見えるところまでスクロールする
  final _headKey = GlobalKey();

  /// 見出しが高くて知らせまで見えないときは、知らせを優先して見せる
  final _noticeKey = GlobalKey();
  String? _problem;

  void _show(String message) {
    setState(() => _problem = message);
    _reveal();
  }

  void _reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _problemFocus.requestFocus();
      final head = _headKey.currentContext;
      if (head == null) return;
      unawaited(
        Scrollable.ensureVisible(
          head,
          duration: Durations.medium2,
          curve: Easing.standard,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
        ).then((_) async {
          final notice = _noticeKey.currentContext;
          if (notice == null || !notice.mounted) return;
          await Scrollable.ensureVisible(
            notice,
            duration: Durations.medium2,
            curve: Easing.standard,
            alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          );
        }),
      );
    });
  }

  @override
  void initState() {
    super.initState();
    _problem = widget.problem;
    if (_problem != null) _reveal();
  }

  @override
  void didUpdateWidget(PageBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.problem == oldWidget.problem) return;
    if (widget.problem case final problem?) {
      _show(problem);
    } else {
      _clear();
    }
  }

  void _clear() {
    if (_problem != null) setState(() => _problem = null);
  }

  @override
  void dispose() {
    _problemFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.title;
    final description = widget.description;
    final heading = [
      if (title != null) ...[
        PageTitle(title),
        if (description != null) Text(description),
      ],
    ];
    final lead = [if (title != null) ...widget.lead];
    final problem = _problem;
    final top = [
      if (heading.isNotEmpty || problem != null)
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 16,
          children: [
            if (heading.isNotEmpty)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 24,
                children: heading,
              ),
            if (problem != null)
              ProblemNotice(
                key: _noticeKey,
                message: problem,
                focusNode: _problemFocus,
              ),
          ],
        ),
      ...lead,
    ];
    // 画面を移る動きがページの地を塗るので、行に直に置いた InkWell の表示が地の下に隠れないよう、その上に描く
    return Material(
      type: MaterialType.transparency,
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 800),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 48,
            children: [
              if (top.isNotEmpty)
                Column(
                  key: _headKey,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 24,
                  children: top,
                ),
              ...widget.children,
            ],
          ),
        ),
      ),
    );
  }
}

/// 小見出しと、その下に並ぶ中身
class PageSection extends StatelessWidget {
  final String title;
  final List<Widget> children;

  const PageSection({super.key, required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 24,
      children: [SectionTitle(title), ...children],
    );
  }
}
