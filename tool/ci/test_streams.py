import json
import subprocess
import sys
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from refresh_catalogs import (HONGGUO, Publication, SeasonIdentity, apply_season_order, canonical_public_page,
                              media_snapshot, playable_encodings, public_encodings, published_rank, published_series,
                              published_video, quality_files, season_identity)
from check_streams import (EPISODES_PER_SHARD, complete_series, probe_url, require_full_inventory, verification_plan,
                           verify_catalogs)
from source_http import fetch_https, verify_seek_ranges
from audit_public import matching_previews
from tempfile import TemporaryDirectory


class PublicEpisodeTests(unittest.TestCase):
    def test_refresh_preview_requires_the_same_bytes_page_duration_and_position(self):
        old = {'id': '21', 'url': 'old', 'page': 'player', 'sha256': 'a' * 64, 'durationMs': 10080,
               'bytes': 200, 'listedMs': 115000}
        file = {'matches_duration': False, 'codec': 'avc1', 'sha256': old['sha256'], 'measured_ms': 10000,
                'bytes': 200, 'range_offsets': [0], 'url': 'new'}
        drama = {'published_ids': ['21', '22'], 'episodes': [old]}
        row = {'files': [file], 'page': 'player', 'episode_number': 1, 'listed_ms': 115000}
        self.assertEqual(list(matching_previews(drama, {'episodes': [row]})), [(old, file)])
        for changed in [dict(row, page='other'), dict(row, episode_number=2), dict(row, listed_ms=98000),
                        dict(row, files=[dict(file, sha256='b' * 64)])]:
            self.assertEqual(list(matching_previews(drama, {'episodes': [changed]})), [])

    def test_season_order_requires_agreement_between_the_public_group_and_sequel(self):
        detail = f'{HONGGUO}/detail?series_id=22'
        group = f'{HONGGUO}/#series-group-11'
        season = {'@type': 'TVSeason', '@id': detail + '#season', 'name': '故事第二季', 'partOfSeries': {'@id': group}}
        parent = {'@type': 'TVSeries', '@id': group, 'containsSeason': [{'@id': season['@id']}]}
        doc = Publication('<script type="application/ld+json">' + json.dumps([season, parent]) + '</script>')
        doc.series_detail = {'first_visible_time': '200000', 'series_name': season['name'],
                             'season_info': {'series_group_id': '11'}}
        sequel = season_identity(doc, detail, season)
        self.assertEqual(sequel, SeasonIdentity('11', '故事第二季', '故事', 2, 200000))
        first = SeasonIdentity('11', '故事', '故事', None, 100000)
        rows = [{'id': '22'}, {'id': '21'}]
        apply_season_order(rows, {'21': first, '22': sequel})
        self.assertEqual([row['season_number'] for row in rows], [2, 1])
        apply_season_order(rows, {'21': SeasonIdentity('11', '另一部', '另一部', None, 100000), '22': sequel})
        self.assertNotIn('season_number', rows[1])
        doc.series_detail['season_info']['series_group_id'] = '12'
        self.assertIsNone(season_identity(doc, detail, season))

    def test_public_page_url_normalizes_verified_routes(self):
        detail = f'{HONGGUO}/detail?series_id=11'
        page = f'{HONGGUO}/player/11/v1_firstEpisode'
        self.assertEqual(canonical_public_page('https://www.hongguoduanju.com/detail/?from=web&series_id=%311#season'), detail)
        self.assertEqual(canonical_public_page(f'{page}/?from=web#episode'), page)
        self.assertEqual(canonical_public_page('https://www.hongguoduanju.com'), HONGGUO + '/')
        for url in [detail + '&series_id=12', detail + '&series_id=', 'http://hongguoduanju.com/player/11',
                    'https://hongguoduanju.com:8443/player/11', 'https://u@hongguoduanju.com/player/11',
                    'https://hongguoduanju.com.example.org/player/11', HONGGUO + r'/player/11\21',
                    HONGGUO + '/player/11%2F21', HONGGUO + '/detail?series_id=%FF']:
            with self.subTest(url=url):
                self.assertIsNone(canonical_public_page(url))

    def test_rank_discovery_only_returns_official_series_pages(self):
        home = Publication('<a href="/rank/hot-real-drama/?from=nav"></a>'
                           '<a href="https://other.example/rank/hot-comic-drama"></a>')
        rank = f'{HONGGUO}/rank/hot-real-drama'
        with patch('check_streams.publication', return_value=home) as fetch:
            self.assertEqual(probe_url('https://www.hongguoduanju.com'),
                             {'page': HONGGUO + '/', 'rank_pages': [rank]})
            fetch.assert_called_once_with(HONGGUO + '/')
        items = [{'position': 1, 'url': HONGGUO + '/detail/?series_id=11&from=rank'},
                 {'position': 2, 'url': 'https://other.example/detail?series_id=12'}]
        ranking = Publication('<script type="application/ld+json">' +
                              json.dumps({'@type': 'ItemList', 'itemListElement': items}) + '</script>')
        with patch('refresh_catalogs.publication', return_value=ranking):
            self.assertEqual(published_rank(rank)['items'], [{'position': 1, 'url': f'{HONGGUO}/detail?series_id=11'}])

    def test_listed_episode_without_media_is_distinct_from_missing_page(self):
        alias = 'v1_secondEpisode'
        page = f'{HONGGUO}/player/11/{alias}'
        season = {'episode': [{'url': page, 'publicId': alias, 'episodeNumber': 2}]}
        with (patch('check_streams.publication', return_value=Publication('')),
              patch('check_streams.public_season', return_value=season)):
            result = probe_url(page + '?from=detail')
            self.assertEqual((result['public_episode_id'], result['episode_number']), (alias, 2))
            self.assertFalse(result['public_media_listed'])
            self.assertEqual(result['files'], [])
        with (patch('check_streams.publication', return_value=Publication('', http_status=404)),
              self.assertRaisesRegex(ValueError, 'HTTP 404')):
            probe_url(page)

    def test_resolution_switch_keeps_distinct_sizes_with_the_same_cut(self):
        def media(label, duration, width, height):
            return label, duration, width, height, {'sha256': label, 'bytes': 100}, 'avc1'
        hd = media('hd', 180000, 1080, 1920)
        sd = media('sd', 179900, 360, 640)
        preview = media('preview', 10000, 240, 426)
        mirror = media('mirror', 179900, 360, 640)
        hevc = (*media('hevc', 180100, 720, 1280)[:-1], 'hvc1')
        choices = quality_files(hd, [preview, sd, hevc, hd, mirror], 180000)
        self.assertEqual([f['url'] for f in choices], ['hd', 'sd', 'hevc'])
        self.assertEqual(quality_files(hd, [preview, hd], 180000), [])

    def test_unconvertible_hdr_keeps_the_other_verified_files(self):
        def file(label, w, h, codec):
            return label, 10000, w, h, {'bytes': 123, 'sha256': label}, codec
        hdr = file('hdr', 2160, 3840, 'hvc1')
        sd = file('sd', 360, 640, 'avc1')
        hd = file('hd', 1080, 1920, 'avc1')
        with patch('transcode_bytevc2.prepare_rendition', side_effect=ValueError('HDR')) as convert:
            primary, choices, assets = playable_encodings([sd, hdr, hd], 10000, Path('.'))
        convert.assert_called_once()
        self.assertEqual(primary, hd)
        self.assertEqual([f['url'] for f in choices], ['hd', 'sd'])
        self.assertEqual(assets, {})

    def test_full_hd_first_episode_does_not_hide_missing_or_duplicate_episodes(self):
        first = {'episode_number': 1, 'full_hd': True, 'missing_published_sizes': []}
        second = {'episode_number': 2, 'full_hd': True, 'missing_published_sizes': []}
        self.assertTrue(complete_series([second, first], 2))
        self.assertFalse(complete_series([first], 2))
        self.assertFalse(complete_series([first, first], 2))
        self.assertFalse(complete_series([first, second, first], 2))
        self.assertFalse(complete_series([first, dict(second, full_hd=False)], 2))
        self.assertFalse(complete_series([first, dict(second, missing_published_sizes=[(720, 1280)])], 2))

    def resolve(self, media, item='22', video_id='#video', page_id='22', series='11', encodings=None, extra=(), available=True):
        page = f'{HONGGUO}/player/11/{page_id}'
        nodes = [{'@type': 'TVEpisode', '@id': page + '#episode', 'url': page, 'episodeNumber': 2,
                  'video': {'@id': page + video_id}, 'partOfSeries': {'@id': HONGGUO + '/detail?series_id=11#series'}},
                 {'@type': 'VideoObject', '@id': page + '#video', 'url': page,
                   'about': {'@id': page + '#episode'}, 'contentUrl': media, 'encoding': encodings}, *extra]
        state = {'loaderData': {'player': {'publicVideoSeo': {'itemId': item, 'seriesId': series, 'available': available}}}}
        doc = Publication(f'<script type="application/ld+json">{json.dumps({"@graph": nodes})}</script>'
                          f'<script>_ROUTER_DATA = {json.dumps(state)};</script>')
        return published_video(doc, '11', page)

    def test_public_mp4_can_move_when_episode_links_agree(self):
        self.assertEqual(self.resolve(HONGGUO + '/publications/part-two.mp4')[:2], ('22', 2))
        self.assertEqual(self.resolve('https://media.hongguoduanju.com/published/part-two.mp4')[:2], ('22', 2))
        self.assertIsNone(self.resolve('https://hongguoduanju.com.example.org/part-two.mp4'))

    def test_public_encodings_without_a_default_url(self):
        base = HONGGUO + '/video/public/22/'
        reference = {'@id': '#hd'}
        graph = [{'@id': '#hd', '@type': 'MediaObject', 'contentUrl': base + '1080p.mp4'}]
        encodings = [reference, {'contentUrl': base + '360p.mp4'}, {'contentUrl': base.replace('/22/', '/23/') + '720p.mp4'}]
        item, _, video = self.resolve(None, encodings=encodings, extra=graph)
        self.assertEqual(public_encodings(video, item), [base + '1080p.mp4', base + '360p.mp4'])
        self.assertIsNone(self.resolve(None, encodings=encodings, extra=graph, available=False))
        self.assertIsNone(self.resolve(None, encodings=[reference], extra=graph * 2))

    def test_detail_links_add_only_episodes_identified_in_the_same_season(self):
        detail = HONGGUO + '/detail?series_id=11'
        node = {'@type': 'TVSeries', 'url': detail, 'numberOfEpisodes': 3}
        metadata = {'loaderData': {'detail_page': {'seriesDetail': {'series_id': '11', 'vid_list': ['21', '22', '23']}}}}
        doc = Publication(f'<script type="application/ld+json">{json.dumps([node])}</script>'
                          f'<script>_ROUTER_DATA = {json.dumps(metadata)};</script>'
                          '<a href="/player/11"></a><a href="/player/11/23"></a><a href="/player/12/22"></a>'
                          '<a href="/player/11/24"></a>')
        with patch('refresh_catalogs.publication', return_value=doc):
            self.assertEqual([e['episodeNumber'] for e in published_series(detail)['episode']], [1, 3])

    def test_conflicting_episode_evidence_is_rejected(self):
        url = HONGGUO + '/video/public/22/360p.mp4'
        for change in [{'item': '23'}, {'video_id': '#other'}, {'page_id': '21'}, {'series': '12'}]:
            with self.subTest(change=change):
                self.assertIsNone(self.resolve(url, **change))
        self.assertIsNone(self.resolve(url.replace('/22/', '/24/')))
        self.assertIsNone(self.resolve('https://different.example/episode.mp4'))

    def test_public_alias_requires_matching_page_and_media_identity(self):
        alias = 'v1_firstEpisode'
        url = f'{HONGGUO}/video/public/{alias}/360p.mp4'
        result = self.resolve(url, item=alias, page_id=alias)
        self.assertEqual(result[:2], (alias, 2))
        self.assertEqual(public_encodings(result[2], alias), [url])
        self.assertIsNone(self.resolve(url, item='v1_secondEpisode', page_id=alias))
        self.assertIsNone(self.resolve(url, item=alias, page_id=alias, available=False))

    def test_unrelated_metadata_cannot_invalidate_the_valid_public_graph(self):
        doc = Publication('<script type="application/ld+json">{broken}</script>'
                          '<script type="application/ld+json">{"@graph":null}</script>'
                          '<script type="application/ld+json">{"@type":"TVSeason"}</script>'
                          '<script>_ROUTER_DATA = {"loaderData":null};</script>')
        self.assertEqual(doc.nodes, [{'@type': 'TVSeason'}])

    def test_media_snapshot_rejects_incomplete_http_responses(self):
        for status in (206, 301, 404):
            with self.subTest(status=status), patch('refresh_catalogs.fetch_https', return_value=(status, b'')):
                with self.assertRaisesRegex(ValueError, 'does not contain a complete file'), media_snapshot(
                        'https://media.example.org/episode.mp4'):
                    pass

    def test_source_shards_cover_every_episode_and_reject_incomplete_input(self):
        count = 2 * EPISODES_PER_SHARD + 1
        ids = [str(n) for n in range(count)]
        records = [{'id': item, 'sha256': f'{int(item):064x}', 'bytes': 10, 'durationMs': 2000, 'listedMs': 2000}
                   for item in ids]
        show = {'id': '11', 'episode_count': count, 'published_ids': ids, 'episodes': records}
        catalogs = {'hongguo': [show], 'comic': [dict(show, id='12')]}
        with self.assertRaisesRegex(ValueError, 'invalid episode inventory'):
            require_full_inventory({'hongguo': [dict(show, episode_count=0, published_ids=[], episodes=[])]})
        require_full_inventory(catalogs)
        expected = [f'{category}-{offset}' for category in catalogs for offset in range(0, count, EPISODES_PER_SHARD)]
        self.assertEqual(verification_plan(catalogs), expected)
        records[-1]['encodings'] = [{'sha256': records[0]['sha256']}]
        with self.assertRaisesRegex(ValueError, 'share media'):
            require_full_inventory(catalogs)
        records.pop()
        records[0]['durationMs'] = 1
        with self.assertRaisesRegex(ValueError, '1 missing, 1 without full media'):
            require_full_inventory(catalogs)

    def test_browser_range_verifies_origin_exposed_header_and_file_length(self):
        headers = {'access-control-allow-origin': ['*'], 'access-control-expose-headers': ['Content-Range'],
                   'content-range': ['bytes 199-199/200']}

        def response(command, **kwargs):
            self.assertEqual(command[command.index('--range') + 1], '199-199')
            Path(command[command.index('--output') + 1]).write_bytes(b'x')
            return subprocess.CompletedProcess(command, 0, json.dumps(headers).encode() + b'\n206')

        url = 'https://media.example.org/episode.mp4'
        with patch('source_http.subprocess.run', side_effect=response):
            self.assertEqual(fetch_https(url, limit=1, timeout=3, browser_range_size=200), (206, b'x'))
            for name, value in [('access-control-allow-origin', ['https://one-site.example']),
                                ('access-control-expose-headers', ['Content-Length']),
                                ('content-range', ['bytes 199-199/201'])]:
                with self.subTest(name=name), patch.dict(headers, {name: value}):
                    with self.assertRaisesRegex(ValueError, 'byte range'):
                        fetch_https(url, limit=1, timeout=3, browser_range_size=200)

    def test_seek_compares_the_middle_range_to_the_complete_response(self):
        with TemporaryDirectory() as directory:
            path = Path(directory) / 'bytes'
            path.write_bytes(b'a' * 4096 + b'b' * 4096 + b'c' * 4096)
            with patch('source_http.fetch_https', side_effect=[(206, b'a' * 4096), (206, b'a' * 4096)]):
                with self.assertRaisesRegex(ValueError, 'offset 4096'):
                    verify_seek_ranges('https://cdn.example.org/test.mp4', path)

    def test_shard_requires_its_episode_to_match_the_verified_season_position(self):
        count = EPISODES_PER_SHARD + 1
        ids = [str(n) for n in range(1, count + 1)]
        show = {'id': '11', 'episode_count': count, 'published_ids': ids, 'episodes': [{'id': item} for item in ids]}
        season = {'numberOfEpisodes': count, 'published_ids': ids, 'episode': []}
        report = {}
        track = {'series_id': '11', 'episode_id': ids[-1], 'episode_number': count, 'full': True,
                 'full_hd': True, 'missing_published_sizes': []}
        with (patch('builtins.print'), patch('check_streams.published_series', return_value=season),
              patch('check_streams.check', return_value=track) as check):
            self.assertEqual(verify_catalogs({'hongguo': [show]}, {}, report, [], strict=True,
                                             shard=f'hongguo-{EPISODES_PER_SHARD}'), [])
            check.assert_called_once_with(('11', {'id': ids[-1]}), {}, {'11': {}}, verify_web=True)
            track['episode_number'] = 1
            with self.assertRaisesRegex(ValueError, 'Stale episode identity or order'):
                verify_catalogs({'hongguo': [show]}, {}, report, [], strict=True, shard=f'hongguo-{EPISODES_PER_SHARD}')
