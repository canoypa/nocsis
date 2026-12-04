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
