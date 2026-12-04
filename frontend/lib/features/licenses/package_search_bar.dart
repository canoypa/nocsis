import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// パッケージを名前で絞り込む
class PackageSearchBar extends StatelessWidget {
  final TextEditingController controller;

  const PackageSearchBar({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return SearchBar(
      controller: controller,
      hintText: 'パッケージを検索',
      // M3 の token は level 3 だが、影は上を流れる中身から浮かせるためのもの。一覧はこの下に
      // 並ぶだけで下をくぐらないので、影を付けず surfaceContainerHigh の色の差で見せる
      elevation: const WidgetStatePropertyAll(0),
      leading: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 8),
        child: Icon(Symbols.search),
      ),
      trailing: [
        ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            if (controller.text.isEmpty) return const SizedBox.shrink();
            return IconButton(
              icon: const Icon(Symbols.close),
              tooltip: '検索をクリア',
              onPressed: controller.clear,
            );
          },
        ),
      ],
    );
  }
}
