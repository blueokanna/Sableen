import 'package:material_ui/material_ui.dart';

import 'design.dart';
import 'library.dart';

class FavoriteButton extends StatelessWidget {
  const FavoriteButton({super.key, required this.library, required this.id});

  final Library library;
  final String id;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: library.favorites,
    builder: (context, favorites, _) {
      final catalogId = library.catalogId(id);
      final saved = favorites.contains(catalogId);
      return IconButton.filledTonal(
        isSelected: saved,
        icon: const Icon(Icons.bookmark_border_rounded),
        selectedIcon: const Icon(Icons.bookmark_rounded),
        tooltip: saved
            ? context.zh('取消收藏', '取消收藏')
            : context.zh('收藏剧目', '收藏劇目'),
        onPressed: () async {
          try {
            await library.toggleFavorite(catalogId);
            selectionFeedback();
          } catch (_) {
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(context.zh('收藏未能保存', '收藏未能儲存'))),
              );
            }
          }
        },
      );
    },
  );
}
