import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'design.dart';
import 'src/rust/api/theater.dart';

class DanmakuSettings {
  const DanmakuSettings({
    this.enabled = true,
    this.rows = 4,
    this.speed = 1,
    this.opacity = .85,
    this.cues = const [],
  });

  final bool enabled;
  final int rows;
  final double speed;
  final double opacity;
  final List<DanmakuCue> cues;

  DanmakuSettings withCues(List<DanmakuCue> value) => DanmakuSettings(
    enabled: enabled,
    rows: rows,
    speed: speed,
    opacity: opacity,
    cues: value,
  );
}

class DanmakuSettingsDialog extends StatefulWidget {
  const DanmakuSettingsDialog({super.key, required this.initial});
  final DanmakuSettings initial;

  @override
  State<DanmakuSettingsDialog> createState() => _DanmakuSettingsDialogState();
}

class _DanmakuSettingsDialogState extends State<DanmakuSettingsDialog> {
  final source = TextEditingController();
  late bool enabled = widget.initial.enabled;
  late int rows = widget.initial.rows;
  late double speed = widget.initial.speed;
  late double opacity = widget.initial.opacity;
  late List<DanmakuCue> cues = widget.initial.cues;
  bool parsing = false;
  bool invalid = false;

  @override
  void dispose() {
    source.dispose();
    super.dispose();
  }

  Future<void> _apply() async {
    final text = source.text.trim();
    if (text.isNotEmpty) {
      setState(() {
        parsing = true;
        invalid = false;
      });
      try {
        cues = await parseDanmaku(json: text);
      } catch (_) {
        if (mounted) {
          setState(() {
            parsing = false;
            invalid = true;
          });
        }
        return;
      }
    }
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    Navigator.pop(
      context,
      DanmakuSettings(
        enabled: enabled,
        rows: rows,
        speed: speed,
        opacity: opacity,
        cues: cues,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(context.zh('弹幕设置', '彈幕設定')),
    content: SizedBox(
      width: 360,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(context.zh('显示弹幕', '顯示彈幕')),
            value: enabled,
            onChanged: (value) => setState(() => enabled = value),
          ),
          Text('${context.zh('显示行数', '顯示行數')} $rows'),
          Slider(
            value: rows.toDouble(),
            min: 1,
            max: 8,
            divisions: 7,
            onChanged: (value) => setState(() => rows = value.round()),
          ),
          Text('${context.zh('滚动速度', '捲動速度')} ${speed.toStringAsFixed(1)}×'),
          Slider(
            value: speed,
            min: .5,
            max: 2,
            divisions: 15,
            onChanged: (value) => setState(() => speed = value),
          ),
          Text('${context.zh('不透明度', '不透明度')} ${(opacity * 100).round()}%'),
          Slider(
            value: opacity,
            min: .2,
            max: 1,
            divisions: 16,
            onChanged: (value) => setState(() => opacity = value),
          ),
          Row(
            children: [
              Expanded(
                child: Text('${context.zh('已载入', '已載入')} ${cues.length}'),
              ),
              if (cues.isNotEmpty)
                TextButton(
                  onPressed: () => setState(() => cues = const []),
                  child: Text(context.zh('移除弹幕', '移除彈幕')),
                ),
            ],
          ),
          TextField(
            controller: source,
            enabled: !parsing,
            maxLines: 3,
            decoration: InputDecoration(
              labelText: context.zh('导入当前集的弹幕 JSON', '匯入目前集的彈幕 JSON'),
              hintText: '[{"time_ms": 1500, "text": "内容"}]',
              errorText: invalid ? context.zh('弹幕格式不正确', '彈幕格式不正確') : null,
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.zh('取消', '取消')),
      ),
      FilledButton(
        onPressed: parsing ? null : _apply,
        child: Text(context.zh('应用', '套用')),
      ),
    ],
  );
}

class DanmakuOverlay extends StatefulWidget {
  const DanmakuOverlay({
    super.key,
    required this.position,
    required this.settings,
  });
  final ValueListenable<int> position;
  final DanmakuSettings settings;

  @override
  State<DanmakuOverlay> createState() => _DanmakuOverlayState();
}

class _DanmakuOverlayState extends State<DanmakuOverlay> {
  final _layoutCache = _DanmakuLayoutCache();

  @override
  void dispose() {
    _layoutCache.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(
      child: CustomPaint(
        painter: _DanmakuPainter(
          widget.position,
          widget.settings,
          _layoutCache,
        ),
      ),
    ),
  );
}

class _DanmakuLayoutCache {
  static const _limit = 64;
  final _text = <String, TextPainter>{};
  double? _width;
  double? _opacity;
  late TextStyle _style;

  void prepare(double width, double opacity) {
    if (width == _width && opacity == _opacity) return;
    clear();
    _width = width;
    _opacity = opacity;
    _style = TextStyle(
      color: Colors.white.withValues(alpha: opacity),
      fontSize: 17,
      fontWeight: FontWeight.w600,
      shadows: const [Shadow(color: Colors.black87, blurRadius: 3)],
    );
  }

  TextPainter get(String text) {
    final retained = _text.remove(text);
    if (retained != null) return _text[text] = retained;
    if (_text.length == _limit) _text.remove(_text.keys.first)?.dispose();
    return _text[text] = TextPainter(
      text: TextSpan(text: text, style: _style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: _width!);
  }

  void clear() {
    for (final layout in _text.values) {
      layout.dispose();
    }
    _text.clear();
  }
}

class _DanmakuPainter extends CustomPainter {
  _DanmakuPainter(this.position, this.settings, this.cache)
    : super(repaint: position);
  final ValueListenable<int> position;
  final DanmakuSettings settings;
  final _DanmakuLayoutCache cache;

  @override
  void paint(Canvas canvas, Size size) {
    final rows = math.min(
      settings.rows,
      math.max(0, (size.height * .45 - 44) ~/ 25),
    );
    if (rows == 0 || size.width <= 0) return;
    final timespan = 8000 / settings.speed;
    final before = position.value - timespan;
    final cues = settings.cues;
    var start = 0;
    var end = cues.length;
    while (start < end) {
      final middle = (start + end) ~/ 2;
      if (cues[middle].timeMs <= before) {
        start = middle + 1;
      } else {
        end = middle;
      }
    }
    final laneEdge = List<double>.filled(rows, double.negativeInfinity);
    cache.prepare(size.width * .85, settings.opacity);
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (var i = start; i < math.min(cues.length, start + rows * 8); i++) {
      final cue = cues[i];
      if (cue.timeMs > position.value) break;
      final painter = cache.get(cue.text);
      final x =
          size.width -
          (position.value - cue.timeMs) /
              timespan *
              (size.width + painter.width);
      final lane = i % rows;
      if (x > laneEdge[lane] + 12) {
        painter.paint(canvas, Offset(x, 44 + 25.0 * lane));
        laneEdge[lane] = x + painter.width;
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_DanmakuPainter oldDelegate) =>
      oldDelegate.settings != settings || oldDelegate.position != position;
}
