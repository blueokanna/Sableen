import 'package:shared_preferences/shared_preferences.dart';

import 'playback_deadline.dart';
import 'src/rust/api/hongguo.dart';
import 'src/rust/api/library.dart';
import 'src/rust/api/media.dart';

const hongguoProfileKey = 'hongguo.profile.v1';

/// Resolves one Hongguo episode through the anonymous device API and returns
/// the loopback URL served by the Rust CENC proxy.
///
/// The profile (install identifiers plus guest cookies) is persisted so the
/// same anonymous device is reused. It contains no account credentials.
Future<String> openHongguoMedia(
  Episode episode, {
  required Future<String> Function(Uri) route,
}) async {
  final store = SharedPreferencesAsync();
  final profile = await store.getString(hongguoProfileKey) ?? '';
  final apiRoute = await route(
    Uri.parse('https://api5-normal-sinfonlinea.fqnovel.com/'),
  );
  final resolution =
      await resolveHongguoPlayback(
        profileJson: profile,
        episodeId: episode.id,
        proxyRoute: apiRoute,
      ).withPlaybackDeadline(
        const Duration(seconds: 75),
        (lateResult) => discardHongguoPlayback(token: lateResult.token),
      );
  var token = resolution.token;
  try {
    try {
      await store.setString(hongguoProfileKey, resolution.profileJson);
    } on Exception {
      // Playback must not depend on persistence; the next launch may register
      // another anonymous device instead.
    }
    if (!resolution.encrypted) return resolution.streamUrl;
    final mediaRoute = await route(Uri.parse(resolution.streamUrl));
    final url = await startHongguoPlayback(token: token, proxyRoute: mediaRoute)
        .withPlaybackDeadline(
          const Duration(seconds: 30),
          (url) => closeCencPlayback(url: url),
        );
    token = '';
    return url;
  } finally {
    if (token.isNotEmpty) await discardHongguoPlayback(token: token);
  }
}

/// Forgets the current anonymous installation. The next playback registers a
/// fresh device.
Future<void> resetHongguoProfile() =>
    SharedPreferencesAsync().remove(hongguoProfileKey);
