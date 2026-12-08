import copy
import json
import unittest
from unittest.mock import patch

from check_flickreels import ASSET, catalog_inputs, parse_segments, public_stream, validate_catalog


class PublisherStreamsTests(unittest.TestCase):
    def test_bundled_records_require_the_manifest_order_and_distinct_bytes(self):
        originals, sources = catalog_inputs()
        catalog = json.loads(ASSET.read_bytes())
        validate_catalog(catalog, originals, sources)
        for field in ('id', 'url', 'sha256'):
            invalid = copy.deepcopy(catalog)
            first, second, *_ = invalid['dramas'][1]['episodes']
            second[field] = first[field]
            with self.subTest(field=field), self.assertRaisesRegex(ValueError, 'Invalid publisher media'):
                validate_catalog(invalid, originals, sources)
        catalog['dramas'][1]['episodes'][0]['mirrors'] = ['https://example.org/episode.mp4']
        with self.assertRaisesRegex(ValueError, 'Invalid publisher media'):
            validate_catalog(catalog, originals, sources)

    def test_episode_metadata_ignores_unrelated_invalid_json_and_rejects_conflicts(self):
        _, sources = catalog_inputs()
        source = sources[1]
        base = 'https://zshipricf.farsunpteltd.net/playlet-hls/'
        video = {'@type': 'VideoObject', 'name': source['episodeName'].format(n=14),
                 'duration': 'PT2M', 'contentUrl': base + 'one.m3u8'}

        def script(obj):
            return '<script type="application/ld+json">' + json.dumps(obj) + '</script>'

        text = '<script type="application/ld+json">{broken</script>' + script([]) + script(video)
        with patch('check_flickreels.get', return_value=text.encode()):
            self.assertEqual(public_stream(source, 14), (video['contentUrl'], 120000))
        conflicting = text + script(dict(video, contentUrl=base + 'two.m3u8'))
        with patch('check_flickreels.get', return_value=conflicting.encode()), self.assertRaisesRegex(ValueError, 'one complete'):
            public_stream(source, 14)

    def test_playlist_requires_ordered_segments_with_durations_and_end_marker(self):
        base = 'https://zshipricf.farsunpteltd.net/playlet-hls/'
        playlist = '#EXTM3U\n#EXT-X-VERSION:3\n#EXTINF:10,\n1.ts?sig=one\n#EXTINF:5.48,\n2.ts\n#EXT-X-ENDLIST'
        self.assertEqual(parse_segments(playlist, base + 'list.m3u8'), ([base + '1.ts?sig=one', base + '2.ts'], 15480))
        for bad in ('#EXT-X-ENDLIST', '#EXTINF:5.48,', '2.ts'):
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                parse_segments(playlist.replace(bad, ''), base + 'list.m3u8')
