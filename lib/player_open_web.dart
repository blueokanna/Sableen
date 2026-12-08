import 'dart:js_interop';

import 'package:media_kit/media_kit.dart';

import 'player_open.dart' show StreamingWorkerUnavailable;

@JS('window.sableenMediaReady')
external JSPromise<JSBoolean> _mediaReady();

Future<void> openPlayerMedia(
  Player player,
  Media media, {
  required bool play,
}) async {
  final uri = Uri.parse(media.uri);
  if (uri.isScheme('http') || uri.isScheme('https')) {
    final ready = await _mediaReady().toDart
        .then((value) => value.toDart)
        .timeout(const Duration(seconds: 5), onTimeout: () => false);
    if (!ready) throw const StreamingWorkerUnavailable();
  }
  await player.open(media, play: play);
}
