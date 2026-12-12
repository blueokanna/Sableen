import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import 'design.dart';
import 'episode_media.dart';
import 'favorite_button.dart';
import 'library.dart';
import 'playback_labels.dart';
import 'src/rust/api/library.dart';

class DramaShelf extends StatelessWidget {
  const DramaShelf({
    super.key,
    required this.library,
    required this.titles,
    required this.columns,
    required this.onOpen,
    required this.emptyText,
    this.history = false,
    this.loadingSeries,
  });

  final Library library;
  final List<Drama> titles;
  final int columns;
  final void Function(Drama, ImageProvider, Episode?) onOpen;
  final String emptyText;
  final bool history;
  final String? loadingSeries;

  @override
  Widget build(BuildContext context) {
    if (titles.isEmpty) {
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 56),
          child: Center(child: Text(emptyText)),
        ),
      );
    }
    final indices = {
      for (final (index, title) in titles.indexed) title.id: index,
    };
    final theme = Theme.of(context);
    final textScale = MediaQuery.textScalerOf(context);
    final density = MediaQuery.devicePixelRatioOf(context);
    // Scrolling changes the sliver constraints every frame. Keep the child
    // delegate until the available width or the shelf's inputs change.
    double? gridWidth;
    late Widget grid;
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        if (gridWidth == constraints.crossAxisExtent) return grid;
        gridWidth = constraints.crossAxisExtent;
        const gap = 12.0;
        final width =
            (constraints.crossAxisExtent - gap * (columns - 1)) / columns;
        final horizontal = columns == 1 || width >= 340;
        final colors = theme.colorScheme;
        final titleStyle =
            (horizontal && width >= 340
                    ? theme.textTheme.titleLarge!
                    : theme.textTheme.titleMedium!)
                .copyWith(height: 1.24, fontWeight: FontWeight.w700);
        final categoryStyle = theme.textTheme.labelSmall!.copyWith(
          color: colors.primary,
          fontWeight: FontWeight.w700,
        );
        final statusStyle = theme.textTheme.bodySmall!;
        const statusLines = 2;
        double lineHeight(TextStyle style) =>
            textScale.scale(style.fontSize!) * (style.height ?? 1.4);
        final textHeight =
            lineHeight(titleStyle) * 2 + lineHeight(statusStyle) * statusLines;
        final extent = horizontal
            ? math.max(
                width >= 340 ? (width * .42).clamp(148.0, 218.0) : 140.0,
                32 + textHeight + lineHeight(categoryStyle),
              )
            : width * 1.34 + textHeight + 24 + (history ? 8 : 0);
        final posterWidth = horizontal
            ? math.min(width * .38, extent * .76)
            : width;
        final pixels = (posterWidth * math.min(2.5, density) / 32).ceil() * 32;
        return grid = SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: gap,
            mainAxisSpacing: 16,
            mainAxisExtent: extent,
          ),
          itemCount: titles.length,
          findChildIndexCallback: (key) =>
              key is ValueKey<String> ? indices[key.value] : null,
          itemBuilder: (context, index) {
            final listed = titles[index];
            final drama = history ? listed : library.guestEdition(listed);
            final origin = library.publishers[drama.id];
            final progress = history ? library.latest(drama.id) : null;
            final start = drama.startingIndex(
              last: history ? progress : library.latestPlayable(drama),
              selectedId: progress?.episode,
            );
            final ep = start == null ? null : drama.episodes[start];
            final loading = loadingSeries == drama.id;
            final coverage = loading
                ? context.zh('正在加载分集…', '正在載入分集…')
                : episodeCoverageLabel(
                    context,
                    drama,
                    canLoadEpisodes: library.canLoadEpisodes(drama),
                  );
            final category = library.catalogId(drama.id) != drama.id
                ? 'FlickReels'
                : origin == Publisher.comic
                ? context.zh('红果漫剧', '紅果漫劇')
                : context.zh('红果短剧', '紅果短劇');
            final asset = library.posters[drama.id];
            final ImageProvider original = asset != null
                ? AssetImage(asset)
                : drama.cover == null
                ? const AssetImage('assets/brand/sableen.png')
                : NetworkImage(
                    drama.cover!,
                    webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
                  );
            final resize = asset != null || (!kIsWeb && drama.cover != null);
            final ImageProvider image = resize
                ? ResizeImage(
                    original,
                    width: pixels.clamp(32, 560),
                    height: (pixels * 3 ~/ 2).clamp(48, 840),
                    policy: ResizeImagePolicy.fit,
                  )
                : original;
            final cover = Image(
              image: image,
              fit: BoxFit.cover,
              excludeFromSemantics: true,
              errorBuilder: (_, _, _) => ColoredBox(
                color: colors.surfaceContainerHigh,
                child: Icon(Icons.movie_outlined, color: colors.primary),
              ),
            );
            final poster = TheaterMotion.reduced(context)
                ? cover
                : Hero(
                    tag: drama.id,
                    createRectTween: TheaterMotion.posterPath,
                    child: cover,
                  );
            final details = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: horizontal
                  ? MainAxisAlignment.center
                  : MainAxisAlignment.start,
              children: [
                if (horizontal)
                  Text(
                    drama.tags.isNotEmpty
                        ? '$category · ${drama.tags.first}'
                        : category,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: categoryStyle,
                  ),
                if (horizontal) const SizedBox(height: 6),
                Text(
                  drama.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: titleStyle,
                ),
                const SizedBox(height: 4),
                Semantics(
                  liveRegion: loading,
                  child: Text(
                    coverage,
                    maxLines: statusLines,
                    overflow: TextOverflow.ellipsis,
                    style: statusStyle.copyWith(
                      color: loading ? colors.primary : colors.onSurfaceVariant,
                    ),
                  ),
                ),
                if (progress != null &&
                    ep != null &&
                    !ep.replacesShorterCut(progress))
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Semantics(
                      label:
                          '${context.zh('已观看', '已觀看')} ${100 * progress.positionMs ~/ math.max(1, progress.durationMs)}%',
                      excludeSemantics: true,
                      child: LinearProgressIndicator(
                        value:
                            progress.positionMs /
                            math.max(1, progress.durationMs),
                        minHeight: 2,
                      ),
                    ),
                  ),
              ],
            );
            final content = horizontal
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(width: posterWidth, child: poster),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          child: details,
                        ),
                      ),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        height: width * 1.34,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            poster,
                            PositionedDirectional(
                              start: 8,
                              end: 8,
                              bottom: 8,
                              child: Align(
                                alignment: AlignmentDirectional.bottomStart,
                                child: DecoratedBox(
                                  decoration: ShapeDecoration(
                                    color: colors.surfaceContainerHigh,
                                    shape: const StadiumBorder(),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 9,
                                      vertical: 3,
                                    ),
                                    child: Text(
                                      category,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.labelSmall
                                          ?.copyWith(color: colors.onSurface),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: Align(
                          alignment: Alignment.topLeft,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                            child: details,
                          ),
                        ),
                      ),
                    ],
                  );
            return Card.filled(
              key: ValueKey(listed.id),
              margin: EdgeInsets.zero,
              color: colors.surfaceContainerLow,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(22),
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  content,
                  Material(
                    type: MaterialType.transparency,
                    child: Semantics(
                      button: true,
                      child: InkWell(
                        onTap: loading
                            ? null
                            : () => onOpen(
                                drama,
                                image,
                                progress == null ||
                                        progress.completed &&
                                            (ep?.isPreview != true ||
                                                ep?.playsHongguoApp == true)
                                    ? null
                                    : ep,
                              ),
                      ),
                    ),
                  ),
                  PositionedDirectional(
                    start: 0,
                    top: 2,
                    width: posterWidth,
                    child: Align(
                      alignment: AlignmentDirectional.topEnd,
                      child: Padding(
                        padding: const EdgeInsetsDirectional.only(end: 2),
                        child: FavoriteButton(library: library, id: drama.id),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
