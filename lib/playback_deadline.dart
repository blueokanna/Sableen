import 'dart:async';

/// Native work can finish after a Dart timeout. Release any handle that the
/// caller can no longer receive, without surfacing a second error from the
/// already-completed request.
extension PlaybackDeadline<T> on Future<T> {
  Future<T> withPlaybackDeadline(
    Duration limit,
    Future<void> Function(T) release,
  ) {
    var expired = false;
    return then((value) async {
      if (expired) {
        try {
          await release(value);
        } catch (_) {
          // The caller already timed out; cleanup is best-effort.
        }
      }
      return value;
    }).timeout(
      limit,
      onTimeout: () {
        expired = true;
        throw TimeoutException('Playback preparation timed out', limit);
      },
    );
  }
}
