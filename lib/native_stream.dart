import 'dart:io';

import 'package:native_proxy_resolver/native_proxy_resolver.dart';

import 'episode_media.dart';
import 'hongguo_playback.dart';
import 'playback_deadline.dart';
import 'publisher_stream.dart';
import 'src/rust/api/library.dart';
import 'src/rust/api/media.dart';

Future<String> systemMediaRoute(Uri uri) async {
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

Future<String?> prepareCencPlayback(Episode episode, String? local) async {
  if (local == null && episode.needsHongguoAppStream) {
    return openHongguoMedia(episode, route: systemMediaRoute);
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
  return openLicensedCencPlayback(
    source: local ?? episode.url,
    size: size,
    licenseUrl: license,
    mediaRoute: mediaRoute,
    licenseRoute: licenseRoute,
  ).withPlaybackDeadline(
    const Duration(seconds: 30),
    (url) => closeCencPlayback(url: url),
  );
}

Future<String> mediaUrl(Episode episode) async {
  if (!isPublisherEpisode(episode)) return episode.url;
  final proxy = await systemMediaRoute(Uri.parse(episode.url));
  final playlist = await publisherPlaylist(proxy, episode);
  await publisherSegments(
    await systemMediaRoute(playlist),
    playlist,
    episode.durationMs!,
  );
  return playlist.toString();
}
