import 'package:material_ui/material_ui.dart';

import 'design.dart';
import 'episode_media.dart';
import 'src/rust/api/library.dart';

String episodeCoverageLabel(
  BuildContext context,
  Drama drama, {
  bool canLoadEpisodes = false,
}) {
  final full = drama.fullEpisodes.length;
  final onDemand = drama.onDemandCount;
  if (onDemand > 0) {
    return full == 0 ? '按需播放 $onDemand 集' : '正片 $full 集 · 按需 $onDemand 集';
  }
  if (full > 0) {
    final total = drama.episodeCount;
    return total == null ? '正片 $full 集' : '正片 $full / $total 集';
  }
  if (canLoadEpisodes) return context.zh('打开加载分集', '開啟載入分集');
  final preview = drama.episodes
      .where((episode) => episode.isPreview)
      .firstOrNull;
  if (preview != null) {
    final seconds = (preview.durationMs! / 1000).round();
    return context.zh('$seconds 秒预览', '$seconds 秒預覽');
  }
  return context.zh('暂无片源', '暫無片源');
}
