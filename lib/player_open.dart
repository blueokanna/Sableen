export 'player_open_web.dart'
    if (dart.library.io) 'player_open_native.dart'
    show openPlayerMedia;

class StreamingWorkerUnavailable implements Exception {
  const StreamingWorkerUnavailable();
}
