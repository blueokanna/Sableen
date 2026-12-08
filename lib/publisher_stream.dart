import 'src/rust/api/library.dart';
import 'src/rust/api/theater.dart';
import 'publisher_sources.dart';

bool isPublisherEpisode(Episode episode) =>
    episode.url.startsWith('https://www.flickreels.net/');

Future<Uri> publisherPlaylist(String proxy, Episode episode) async {
  final sources = await PublisherSource.sources;
  final source = sources
      .where((s) => episode.url.startsWith(s.pageBase))
      .firstOrNull;
  if (source == null) throw const FormatException('Unknown publisher edition');
  final number = int.tryParse(episode.url.substring(source.pageBase.length));
  if (number == null ||
      number < 1 ||
      episode.url != '${source.pageBase}$number') {
    throw const FormatException('Invalid episode page');
  }
  final expectedName = source.episodeName.replaceAll('{n}', '$number');
  final durationMs = episode.durationMs;
  if (durationMs == null || durationMs <= 0) {
    throw const FormatException('Missing publisher episode duration');
  }
  try {
    return Uri.parse(
      await fetchPublisherPlaylist(
        page: episode.url,
        expectedName: expectedName,
        durationMs: durationMs,
        proxyRoute: proxy,
      ),
    );
  } catch (_) {
    throw const FormatException('Expected one matching public episode stream');
  }
}

Future<List<Uri>> publisherSegments(
  String proxy,
  Uri playlist,
  int durationMs,
) async {
  try {
    final segments = await fetchPublisherSegments(
      playlist: playlist.toString(),
      durationMs: durationMs,
      proxyRoute: proxy,
    );
    return segments.map(Uri.parse).toList(growable: false);
  } catch (_) {
    throw const FormatException('Invalid public episode playlist');
  }
}
