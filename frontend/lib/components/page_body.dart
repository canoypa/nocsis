import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/page_title.dart';

/// ページの見出しと説明、その下に並ぶ区画。区画どうしの間はここで決める
class PageBody extends StatelessWidget {
  /// アプリバーが画面の題を出しているときは null
  final String? title;
  final String? description;

  /// 説明のすぐ下に、区画に分けずに置くもの。説明が指す URL など
  final List<Widget> lead;

  /// 区画。ふつうは [PageSection]
  final List<Widget> children;

  const PageBody({
    super.key,
    this.title,
    this.description,
    this.lead = const [],
    required this.children,
  }) : assert(title != null || description == null, '説明は見出しの下にだけ出す');

  @override
  Widget build(BuildContext context) {
    final title = this.title;
    final description = this.description;

    return Align(
      alignment: Alignment.topLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 800),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 48,
          children: [
            if (title != null)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 24,
                children: [
                  PageTitle(title),
                  if (description != null) Text(description),
                  ...lead,
                ],
              ),
            ...children,
          ],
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
