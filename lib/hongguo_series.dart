import 'episode_media.dart';
import 'hongguo_session.dart';
import 'native_stream.dart';
import 'src/rust/api/hongguo.dart';
import 'src/rust/api/library.dart';

/// Fetches the complete episode list for one Red Fruit series through the
/// anonymous app API. Existing verified public previews/full files are kept;
/// missing entries become app-backed episodes with no web fallback.
Future<Drama> hydrateHongguoSeries(Drama drama) async {
  final apiRoute = await systemMediaRoute(hongguoOrigin);
  final series = await hongguoSession.run<HongguoSeries>(
    (profile) => loadHongguoSeries(
      profileJson: profile,
      seriesId: drama.id,
      proxyRoute: apiRoute,
    ).timeout(const Duration(seconds: 75)),
    (value) => value.profileJson,
  );
  final existing = {for (final episode in drama.episodes) episode.id: episode};
  final episodes = <Episode>[];
  final published = <String>[];
  for (final episode in series.episodes) {
    published.add(episode.id);
    if (!episode.playable) continue;
    final current = existing[episode.id];
    episodes.add(
      current != null && (current.isFullLength || current.isPreview)
          ? current
          : Episode(id: episode.id, title: episode.title, url: ''),
    );
  }
  if (episodes.isEmpty) {
    throw const FormatException('No playable episodes in this series');
  }
  return Drama(
    id: drama.id,
    title: series.title.isEmpty || series.title == drama.id
        ? drama.title
        : series.title,
    tags: drama.tags,
    cover: drama.cover,
    seriesGroup: drama.seriesGroup,
    seasonNumber: drama.seasonNumber,
    episodeCount: series.episodeCount,
    publishedIds: published,
    episodes: episodes,
  );
}
