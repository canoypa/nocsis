import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nocsis/components/notice_text.dart';
import 'package:nocsis/components/skeleton.dart';
import 'package:nocsis/features/licenses/licenses_load_error.dart';
import 'package:nocsis/features/licenses/licenses_provider.dart';

/// 名前に [query] を含むパッケージの一覧
class PackageList extends ConsumerWidget {
  final String query;

  /// 選ばれている印を付けるパッケージ。一覧と全文を並べるときだけ渡す
  final String? selected;
  final ValueChanged<String> onSelected;
  final EdgeInsets padding;
  final ShapeBorder? itemShape;

  /// 読み込めなかったことを出すか。一覧と全文を並べるときは、全文の側にだけ出すので false にする
  final bool showsLoadError;

  const PackageList({
    super.key,
    required this.query,
    required this.onSelected,
    required this.padding,
    this.selected,
    this.itemShape,
    this.showsLoadError = true,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final snapshot = ref.watch(licensesProvider);

    return switch (snapshot) {
      AsyncData(value: final packages) => () {
        final keyword = query.trim().toLowerCase();
        final names = [
          for (final package in packages)
            if (package.name.toLowerCase().contains(keyword)) package.name,
        ];

        if (names.isEmpty) {
          return _Message(padding: padding, text: '一致するパッケージはありません。');
        }

        // 選ばれている印の色は、いちばん近い Material に描かれる。一覧の外の検索欄の後ろに
        // はみ出さないよう、一覧の範囲に Material を置いて切る
        return Material(
          type: MaterialType.transparency,
          clipBehavior: Clip.hardEdge,
          child: ListView.builder(
            key: const PageStorageKey(('packages',)),
            padding: padding,
            itemCount: names.length,
            itemBuilder: (context, i) {
              final name = names[i];
              return ListTile(
                title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                selected: name == selected,
                selectedColor: colorScheme.onSecondaryContainer,
                selectedTileColor: colorScheme.secondaryContainer,
                shape: itemShape,
                onTap: () => onSelected(name),
              );
            },
          ),
        );
      }(),
      // 失敗すると Riverpod は読み込み中に戻して読み直し続けるので、その間も失敗を出す
      _ when snapshot.hasError =>
        showsLoadError
            ? LicensesLoadError(padding: padding + const EdgeInsets.all(16))
            : const SizedBox.shrink(),
      _ => _PackageListSkeleton(padding: padding),
    };
  }
}

class _Message extends StatelessWidget {
  final EdgeInsets padding;
  final String text;

  const _Message({required this.padding, required this.text});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding.add(const EdgeInsets.all(16)),
      child: NoticeText(text),
    );
  }
}

class _PackageListSkeleton extends StatelessWidget {
  final EdgeInsets padding;

  const _PackageListSkeleton({required this.padding});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Skeleton(
        child: Column(
          children: [
            for (final width in [120.0, 80.0, 160.0, 100.0, 140.0, 90.0])
              ListTile(
                title: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: SkeletonBlock(width: width),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
