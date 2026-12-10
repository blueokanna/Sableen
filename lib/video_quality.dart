import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'design.dart';
import 'player_sheet.dart';
import 'src/rust/api/library.dart';

String? videoQualitySize(int width, int height) =>
    width > 0 && height > 0 ? '$width×$height' : null;

Future<void> showVideoQuality({
  required BuildContext context,
  required Player player,
  required Episode episode,
  required ValueChanged<VideoEncoding> selectFile,
  required bool Function() isCurrent,
  required bool rotated,
}) async {
  final state = player.state;
  final width = state.width ?? 0, height = state.height ?? 0;
  final dimensions = videoQualitySize(width, height);
  final files = episode.encodings ?? const <VideoEncoding>[];
  if (dimensions == null && files.isEmpty) return;
  final tracks = <(int, int), VideoTrack>{};
  if (!kIsWeb) {
    for (final track in state.tracks.video) {
      final w = track.w ?? 0, h = track.h ?? 0;
      if (track.image != true && track.albumart != true && w > 0 && h > 0) {
        tracks.putIfAbsent((w, h), () => track);
      }
    }
  }
  final choices =
      <({String size, bool selected, VideoEncoding? file, VideoTrack? track})>[
        for (final file in files)
          (
            size: '${file.width}×${file.height}',
            selected: tracks.length > 1 && dimensions != null
                ? (file.width, file.height) == (width, height)
                : file.sha256 == episode.sha256,
            file: file,
            track: file.sha256 == episode.sha256
                ? tracks[(file.width, file.height)]
                : null,
          ),
        for (final entry in tracks.entries)
          if (!files.any((file) => (file.width, file.height) == entry.key))
            (
              size: '${entry.key.$1}×${entry.key.$2}',
              selected: entry.key == (width, height),
              file: null,
              track: entry.value,
            ),
      ];
  final current = dimensions ?? choices.first.size;
  final result = await showPlayerSheet<int>(
    context: context,
    rotated: rotated,
    builder: (ctx) => ListView(
      shrinkWrap: true,
      children: [
        ListTile(
          title: Text(ctx.zh('清晰度', '畫質')),
          subtitle: Text(
            choices.length < 2
                ? ctx.zh('当前可用 $current', '目前可用 $current')
                : ctx.zh('选择播放分辨率', '選擇播放解析度'),
          ),
        ),
        if (choices.length > 1)
          for (final (i, choice) in choices.indexed)
            ListTile(
              title: Text(choice.size),
              selected: choice.selected,
              trailing: choice.selected
                  ? const Icon(Icons.check_rounded)
                  : null,
              onTap: () => Navigator.pop(ctx, i),
            ),
      ],
    ),
  );
  if (result == null || !context.mounted || !isCurrent()) return;
  final choice = choices[result];
  if (choice.selected) return;
  if (choice.track case final track?) {
    if (!player.state.tracks.video.contains(track)) return;
    try {
      await player.setVideoTrack(track);
    } catch (_) {
      if (context.mounted && isCurrent()) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.zh('分辨率切换失败', '解析度切換失敗'))),
        );
      }
    }
  } else if (choice.file case final file?) {
    selectFile(file);
  }
}
