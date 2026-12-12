import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sableen/series_cache.dart';
import 'package:sableen/src/rust/api/library.dart';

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
    expect(restored.drama.publishedIds, ids);
    expect(restored.drama.episodeCount, 466);
    expect(restored.drama.tags, ['家庭']);
    expect(restored.drama.episodes, isEmpty);
    expect(restored.savedAt, 0);
  });

  test(
    'Existing v1 cache entries and compact on-demand entries can coexist',
    () {
      final cached = decodeSeriesCache(
        jsonEncode({
          'version': 1,
          'series': [
            {
              'savedAt': 1765300000,
              'comic': true,
              'drama': {
                'id': '30001',
                'title': '新篇',
                'tags': ['奇幻'],
                'publishedIds': ['40001', '40002'],
                'episodes': [
                  {
                    'id': '40001',
                    'title': '第1集',
                    'url': '',
                    'mirrors': null,
                    'bytes': null,
                    'encodings': [],
                    'durationMs': null,
                  },
                  {'id': '40002', 'title': '第2集', 'encodings': []},
                ],
              },
            },
          ],
        }),
      );
      final restored = decodeSeriesCache(encodeSeriesCache(cached)).single;
      expect(restored.comic, isTrue);
      expect(restored.drama.publishedIds, ['40001', '40002']);
      expect(restored.drama.episodes.map((episode) => episode.id), [
        '40001',
        '40002',
      ]);
      expect(
        restored.drama.episodes.map((episode) => episode.url),
        everyElement(isEmpty),
      );
    },
  );

  test('Hydrated series survive an encode/decode round trip', () {
    final hash = List.filled(64, 'a').join();
    final encoding = VideoEncoding(
      width: 1080,
      height: 1920,
      url: 'https://example.test/video.mp4',
      bytes: 5040772,
      sha256: hash,
      clearKeyUrl: 'https://example.test/key',
    );
    final episodes = [
      for (var i = 1; i <= 466; i++)
        Episode(
          id: '77061127263045$i',
          title: '第$i集',
          url: '',
          durationMs: 60000 + i,
        ),
    ];
    episodes[0] = Episode(
      id: episodes[0].id,
      title: '第1集',
      url: 'https://example.test/preview.mp4',
      clearKeyUrl: 'https://example.test/key',
      page: 'https://hongguoduanju.com/player/1',
      bytes: 1234,
      sha256: List.filled(64, 'b').join(),
      mirrors: const ['https://mirror.test/preview.mp4'],
      encodings: [encoding],
      durationMs: 60000,
      listedMs: 900000,
    );
    final drama = Drama(
      id: '7706110640078736408',
      title: '搭讪之王',
      tags: const ['都市', '逆袭'],
      cover: 'https://example.test/cover.webp',
      episodeCount: 466,
      publishedIds: [for (final episode in episodes) episode.id],
      episodes: episodes,
    );
    final payload = encodeSeriesCache([
      CachedSeries(drama: drama, savedAt: 1765300000),
    ]);
    expect(payload.length, lessThan(400000));
    final decoded = decodeSeriesCache(payload).single;
    expect(decoded.savedAt, 1765300000);
    expect(decoded.drama.id, drama.id);
    expect(decoded.drama.title, drama.title);
    expect(decoded.drama.episodeCount, 466);
    expect(decoded.drama.episodes, hasLength(466));
    expect(decoded.drama.episodes.first.title, '第1集');
    expect(decoded.drama.episodes.first.mirrors, hasLength(1));
    expect(decoded.drama.episodes.first.encodings?.single.width, 1080);
    expect(decoded.drama.episodes.last.url, isEmpty);
  });

  test('Damaged records are skipped without discarding valid series', () {
    final valid = encodeSeriesCache([
      CachedSeries(
        drama: const Drama(
          id: '1',
          title: '正常剧目',
          tags: [],
          episodes: [Episode(id: '2', title: '第1集', url: '')],
        ),
        savedAt: 2,
      ),
    ]);
    expect(decodeSeriesCache(valid), hasLength(1));
    expect(decodeSeriesCache('{"version":1,"series":[{"drama":{}}]}'), isEmpty);
    expect(() => decodeSeriesCache('not json'), throwsFormatException);
    expect(
      () => decodeSeriesCache('{"version":99,"series":[]}'),
      throwsFormatException,
    );
  });
}
