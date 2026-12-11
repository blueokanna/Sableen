import 'package:shared_preferences/shared_preferences.dart';

import 'episode_media.dart';
import 'hongguo_playback.dart';
import 'native_stream.dart';
import 'playback_deadline.dart';
import 'src/rust/api/hongguo.dart';
import 'src/rust/api/library.dart';

/// Fetches the complete episode list for one Red Fruit series through the
/// anonymous app API. Existing verified public previews/full files are kept;
/// missing entries become app-backed episodes with no web fallback.
Future<Drama> hydrateHongguoSeries(Drama drama) async {
  final store = SharedPreferencesAsync();
  final profile = await store.getString(hongguoProfileKey) ?? '';
  final apiRoute = await systemMediaRoute(
    Uri.parse('https://api5-normal-sinfonlinea.fqnovel.com/'),
  );
  final series = await loadHongguoSeries(
    profileJson: profile,
    seriesId: drama.id,
    proxyRoute: apiRoute,
  ).withPlaybackDeadline(const Duration(seconds: 75), (_) async {});
  try {
    await store.setString(hongguoProfileKey, series.profileJson);
  } on Exception {
    // A transient storage failure must not hide a successfully loaded list.
  }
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
