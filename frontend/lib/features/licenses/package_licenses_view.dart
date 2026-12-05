import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/skeleton.dart';
import 'package:nocsis/features/licenses/licenses_provider.dart';
import 'package:nocsis/features/licenses/package_licenses.dart';

/// 1行が長くなりすぎて読みにくくならないよう、全文の幅に上限を付ける
const _maxTextWidth = 720.0;

/// [package] に付いたライセンスの全文
class PackageLicensesView extends ConsumerWidget {
  final String package;
  final EdgeInsets padding;

  const PackageLicensesView({
    super.key,
    required this.package,
    required this.padding,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snapshot = ref.watch(licensesProvider);

    return switch (snapshot) {
      AsyncData(value: final packages) => switch (packages
          .where((p) => p.name == package)
          .firstOrNull) {
        final found? => _LicenseTexts(package: found, padding: padding),
        null => _Message(padding: padding, text: 'パッケージが見つかりません。'),
      },
      // 失敗すると Riverpod は読み込み中に戻して読み直し続けるので、その間も失敗を出す
      _ when snapshot.hasError => _Message(
        padding: padding,
        text: 'ライセンスを読み込めませんでした。',
      ),
      _ => _LicenseTextsSkeleton(package: package, padding: padding),
    };
  }
}

class _LicenseTexts extends StatelessWidget {
  final PackageLicenses package;
  final EdgeInsets padding;

  const _LicenseTexts({required this.package, required this.padding});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final count = package.licenses.length;

    // 数千段落あるパッケージもあるので、段落ごとに遅延して組み立てる
    final items = <Widget>[
      Text(package.name, style: theme.textTheme.headlineSmall),
      const SizedBox(height: 8),
      Text(
        'ライセンス $count 件',
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      const SizedBox(height: 24),
      for (final (i, paragraphs) in package.licenses.indexed) ...[
        if (i > 0) const Divider(height: 48),
        for (final (j, paragraph) in paragraphs.indexed)
          Padding(
            padding: EdgeInsets.only(top: j > 0 ? 12 : 0),
            child: _Paragraph(paragraph),
          ),
      ],
    ];

    return SelectionArea(
      child: ListView.builder(
        key: PageStorageKey(('package', package.name)),
        padding: padding,
        itemCount: items.length,
        itemBuilder: (context, i) => Align(
          alignment: AlignmentDirectional.topStart,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _maxTextWidth),
            child: items[i],
          ),
        ),
      ),
    );
  }
}

class _Paragraph extends StatelessWidget {
  final LicenseParagraph paragraph;

  const _Paragraph(this.paragraph);

  @override
  Widget build(BuildContext context) {
    final text = Text(
      paragraph.text,
      style: Theme.of(context).textTheme.bodyMedium,
    );

    if (paragraph.indent == LicenseParagraph.centeredIndent) {
      return Center(child: text);
    }

    return Padding(
      padding: EdgeInsetsDirectional.only(start: 16.0 * paragraph.indent),
      child: SizedBox(width: double.infinity, child: text),
    );
  }
}

class _Message extends StatelessWidget {
  final EdgeInsets padding;
  final String text;

  const _Message({required this.padding, required this.text});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      padding: padding,
      child: Text(
        text,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// 読み込み中の [_LicenseTexts]
class _LicenseTextsSkeleton extends StatelessWidget {
  final String package;
  final EdgeInsets padding;

  const _LicenseTextsSkeleton({required this.package, required this.padding});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: padding,
      child: Align(
        alignment: AlignmentDirectional.topStart,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _maxTextWidth),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(package, style: textTheme.headlineSmall),
              const SizedBox(height: 8),
              // 件数は1つの値なので skeleton にせず、行の高さだけ空けておく
              Text('', style: textTheme.bodyMedium),
              const SizedBox(height: 24),
              Skeleton(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final width in [320.0, 280.0, 300.0, 180.0]) ...[
                      SkeletonBlock(width: width),
                      const SizedBox(height: 12),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
