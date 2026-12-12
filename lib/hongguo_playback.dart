import 'hongguo_session.dart';
import 'playback_deadline.dart';
import 'playback_source.dart';
import 'src/rust/api/hongguo.dart';
import 'src/rust/api/library.dart';
import 'src/rust/api/media.dart';

/// Resolves one Hongguo episode through the anonymous device API and returns
/// the loopback URL served by the Rust CENC proxy.
///
/// The profile (install identifiers plus guest cookies) is persisted so the
/// same anonymous device is reused. It contains no account credentials.
Future<PlaybackSource> openHongguoMedia(
  Episode episode,
  PlaybackRequest request, {
  required Future<String> Function(Uri) route,
}) async {
  final apiRoute = await route(hongguoOrigin);
  request.checkActive();
  final resolution = await hongguoSession.run<HongguoPlayback>((profile) {
    request.checkActive();
    return resolveHongguoPlayback(
      profileJson: profile,
      episodeId: episode.id,
      proxyRoute: apiRoute,
      preferredShortEdge: request.shortEdge,
    ).withPlaybackDeadline(
      const Duration(seconds: 75),
      (lateResult) => discardHongguoPlayback(token: lateResult.token),
    );
  }, (value) => value.profileJson);
  PlaybackSource source(String url) => PlaybackSource(
    url,
    qualities: resolution.qualities,
    selected: resolution.selected,
  );
  var token = resolution.token;
  try {
    request.checkActive();
    if (request.exact && resolution.selected != request.shortEdge) {
      throw const FormatException('Selected resolution is no longer available');
    }
    if (!resolution.encrypted) return source(resolution.streamUrl);
    final mediaRoute = await route(Uri.parse(resolution.streamUrl));
    request.checkActive();
    final url = await startHongguoPlayback(token: token, proxyRoute: mediaRoute)
        .withPlaybackDeadline(
          const Duration(seconds: 30),
          (url) => closeCencPlayback(url: url),
        );
    token = '';
    return source(url);
  } finally {
    if (token.isNotEmpty) await discardHongguoPlayback(token: token);
  }
}

/// Forgets the current anonymous installation. The next playback registers a
/// fresh device.
Future<void> resetHongguoProfile() => hongguoSession.reset();
