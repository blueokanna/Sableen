import 'dart:io';

import 'package:native_proxy_resolver/native_proxy_resolver.dart';

import 'episode_media.dart';
import 'hongguo_playback.dart';
import 'playback_deadline.dart';
import 'playback_source.dart';
import 'publisher_stream.dart';
import 'src/rust/api/library.dart';
import 'src/rust/api/media.dart';

final _routes = <Uri, Future<String>>{};

Future<String> systemMediaRoute(Uri uri) => _routes.putIfAbsent(
  uri,
  () => _resolveRoute(uri).whenComplete(() {
    _routes.remove(uri);
  }),
);

Future<String> _resolveRoute(Uri uri) async {
  final result = await SystemProxy.resolveDetailed(uri)
      .timeout(const Duration(seconds: 12));
  if (result.error != null &&
      result.entries.every((e) => e.isDirect) &&
      (result.source == ProxySource.unknown ||
          result.source == ProxySource.pac ||
          result.pacUrl != null && result.source != ProxySource.manual)) {
    throw HttpException('System proxy unavailable (${result.source.name})');
  }
  if (!result.entries.any((e) => e.isSupportedByDartIo)) {
    throw const HttpException('Unsupported system proxy');
  }
  return result.toFindProxyString();
}

bool prefetchableMedia(Episode episode) =>
    episode.clearKeyUrl == null &&
    !episode.needsHongguoAppStream &&
    isPublisherEpisode(episode);

Future<PlaybackSource?> prepareCencPlayback(
  Episode episode,
  String? local,
  PlaybackRequest request,
) async {
  if (local == null && episode.needsHongguoAppStream) {
    return openHongguoMedia(episode, request, route: systemMediaRoute);
  }
  final license = episode.clearKeyUrl;
  if (license == null) return null;
  final size = episode.bytes;
  if (size == null || size <= 0) {
    throw const FormatException('Missing CENC file size');
  }
  final (mediaRoute, licenseRoute) = await (
    local == null
        ? systemMediaRoute(Uri.parse(episode.url))
        : Future.value('DIRECT'),
    systemMediaRoute(Uri.parse(license)),
  ).wait;
  request.checkActive();
  final url =
      await openLicensedCencPlayback(
        source: local ?? episode.url,
        size: size,
        licenseUrl: license,
        mediaRoute: mediaRoute,
        licenseRoute: licenseRoute,
      ).withPlaybackDeadline(
        const Duration(seconds: 30),
        (url) => closeCencPlayback(url: url),
      );
  return PlaybackSource(url);
}

final _playlists = <(String, int?), Future<String>>{};

Future<String> mediaUrl(Episode episode) {
  if (!isPublisherEpisode(episode)) return Future.value(episode.url);
  // A prefetch can still be resolving when the viewer skips to the episode.
  final key = (episode.url, episode.durationMs);
  return _playlists.putIfAbsent(
    key,
    () => _playlistUrl(episode).whenComplete(() {
      _playlists.remove(key);
    }),
  );
}

Future<String> _playlistUrl(Episode episode) async {
  final proxy = await systemMediaRoute(Uri.parse(episode.url));
  final playlist = await publisherPlaylist(proxy, episode);
  await publisherSegments(
    await systemMediaRoute(playlist),
    playlist,
    episode.durationMs!,
  );
  return playlist.toString();
}
