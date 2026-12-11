enum StallAction { wait, reopen, stop }

/// Samples the decoder's playhead and buffered end using a monotonic clock.
class PlaybackStall {
  static const timeout = Duration(seconds: 8);
  int _retries = 0;
  Duration? _lastProgress;
  Duration _position = Duration.zero;
  Duration _buffered = Duration.zero;

  void suspend() => _lastProgress = null;

  Duration get retryDelay => Duration(seconds: _retries);

  StallAction requestRetry() {
    if (_retries >= 2) return StallAction.stop;
    _retries++;
    return StallAction.reopen;
  }

  StallAction observe(Duration now, Duration position, Duration buffered) {
    if (_lastProgress == null || position > _position || buffered > _buffered) {
      _position = position;
      _buffered = buffered;
      _lastProgress = now;
      return StallAction.wait;
    }
    if (now - _lastProgress! < timeout) return StallAction.wait;
    suspend();
    return requestRetry();
  }
}
