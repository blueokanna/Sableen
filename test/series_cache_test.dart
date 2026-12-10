import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sableen/series_cache.dart';

void main() {
  test('Legacy progress retains episode IDs without importing media URLs', () {
    final ids = [for (var i = 1; i <= 466; i++) 'episode-$i'];
    final data = jsonEncode({
      'version': 1,
      'series': [
        {
          'drama': {
            'id': 'series',
            'title': '剧集',
            'tags': ['家庭'],
            'episodeCount': 466,
            'publishedIds': ids,
            'episodes': [
              for (final id in ids)
                {'id': id, 'url': 'https://example.test/old.mp4'},
            ],
          },
        },
        {'drama': {}},
      ],
    });
    final restored = decodeSeriesCache(data).single;
    expect(restored.publishedIds, ids);
    expect(restored.episodeCount, 466);
    expect(restored.tags, ['家庭']);
    expect(restored.episodes, isEmpty);
  });

  test('Invalid cache versions and malformed JSON are rejected', () {
    expect(() => decodeSeriesCache('not json'), throwsFormatException);
    expect(
      () => decodeSeriesCache('{"version":99,"series":[]}'),
      throwsFormatException,
    );
  });
}
