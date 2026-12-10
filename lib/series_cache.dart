import 'dart:convert';

import 'src/rust/api/library.dart';

/// Earlier installs stored expanded episode lists under this key. Read only
/// catalog metadata so existing history and favorites still resolve.
const seriesCacheKey = 'series.v1.hydrated';

List<Drama> decodeSeriesCache(String source) {
  if (source.length > 8 << 20) throw const FormatException('Oversized cache');
  final root = jsonDecode(source);
  if (root is! Map || root['version'] != 1 || root['series'] is! List) {
    throw const FormatException('Invalid series cache');
  }
  final records = root['series'] as List;
  if (records.length > 12) throw const FormatException('Too many series');
  final titles = <String, Drama>{};
  for (final record in records) {
    try {
      if (record is! Map || record['drama'] is! Map) continue;
      final data = record['drama'] as Map;
      final episodes = data['episodes'];
      if (episodes is! List || episodes.isEmpty || episodes.length > 4000) {
        continue;
      }
      final order =
          data['publishedIds'] ??
          [
            for (final e in episodes)
              if (e is Map) e['id'],
          ];
      final ids = _strings(order, 20000, 96);
      final id = _text(data['id'], 96);
      titles.putIfAbsent(
        id,
        () => Drama(
          id: id,
          title: _text(data['title'], 400),
          tags: _strings(data['tags'], 32, 64),
          cover: data['cover'] == null ? null : _text(data['cover'], 4096),
          seriesGroup: data['seriesGroup'] == null
              ? null
              : _text(data['seriesGroup'], 64),
          seasonNumber: _number(data['seasonNumber']),
          episodeCount: _number(data['episodeCount']),
          publishedIds: ids,
          episodes: const [],
        ),
      );
    } on FormatException {
      continue;
    }
  }
  return titles.values.toList(growable: false);
}

String _text(Object? value, int limit) {
  if (value is! String || value.isEmpty || value.length > limit) {
    throw const FormatException('Invalid cached text');
  }
  return value;
}

List<String> _strings(Object? value, int count, int length) {
  if (value is! List || value.length > count) {
    throw const FormatException('Invalid cached list');
  }
  return [for (final item in value) _text(item, length)];
}

int? _number(Object? value) {
  if (value == null) return null;
  if (value is! int || value < 0 || value > 100000) {
    throw const FormatException('Invalid count');
  }
  return value;
}
