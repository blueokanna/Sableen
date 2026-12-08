"""Verify the bundled Hongguo media against its public player metadata."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
import os
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from publisher_feed import download_feed, find_catalog_title, parse_feed
from refresh_catalogs import (COMPATIBILITY_CODECS, DETAIL_PAGE, HONGGUO, PLAYER_PAGE, RANK_PAGE, RANKS, ROOT,
                              canonical_public_page, decode_end, episode_sources, fingerprint, has_full_file,
                              listed_ms, media_snapshot, publication, public_encodings, public_season, published_rank,
                              published_series, published_video, video_track)
from source_http import fetch_https, verify_seek_ranges


EPISODES_PER_SHARD = 200


def decode_complete(path, duration):
    output = subprocess.check_output([
        os.environ.get('SABLEEN_FFMPEG', 'ffmpeg'), '-nostdin', '-v', 'error', '-xerror', '-err_detect', 'explode',
        '-protocol_whitelist', 'file', '-f', 'mov', '-i', str(path), '-map', '0:v:0', '-map', '0:a?',
        '-progress', 'pipe:1', '-nostats', '-f', 'null', '-',
    ], text=True, timeout=max(60, duration // 500 + 30))
    progress = dict(line.split('=', 1) for line in output.splitlines() if '=' in line)
    frames = int(progress.get('frame', 0))
    if progress.get('progress') != 'end' or frames < 1:
        raise ValueError('No complete decode of the video stream')
    decode_end(path, duration)
    return frames


def check_file(path, source_hash, *, deep=False):
    duration, width, height, codec = video_track(path)
    if codec != 'avc1' and codec not in COMPATIBILITY_CODECS:
        raise ValueError(f'Unsupported playback codec {codec} for {source_hash}')
    decode = decode_complete if deep else decode_end
    decode(path, duration)
    if codec in COMPATIBILITY_CODECS:
        record = json.loads((ROOT.parent / 'renditions/index.json').read_bytes())[source_hash]
        asset = ROOT.parent / 'renditions' / (record['sha256'] + '.mp4')
        if fingerprint(asset) != record:
            raise ValueError(f'Converted media changed for {source_hash}')
        actual, w, h, tag = video_track(asset)
        if tag != 'avc1' or abs(duration - actual) > 100 or (width, height) != (w, h):
            raise ValueError(f'Converted track differs from source for {source_hash}')
        decode(asset, actual)
    return duration, width, height, codec


def check(record, feed=None, public_episodes=None, *, verify_web=False):
    series, episode = record
    catalog_page = episode.get('page')
    item_id = episode['id']
    player = None
    if catalog_page is not None:
        player = PLAYER_PAGE.fullmatch(catalog_page) if isinstance(catalog_page, str) else None
        if player is None or player[1] != series or player[2] not in (None, item_id):
            raise ValueError('Invalid player page')
    media = episode['url']
    delivery = (feed or {}).get(series, {}).get(item_id)
    entry = (public_episodes or {}).get(series, {}).get(item_id)
    listed_page = entry['url'] if entry else None
    if listed_page is None and (not delivery or public_episodes is None):
        listed_page = catalog_page
    page = listed_page or catalog_page or f'{series}/{item_id}'
    resolved = (published_video(publication(listed_page), series, listed_page, include_metadata=delivery is not None)
                if listed_page else None)
    if not resolved and not delivery:
        raise ValueError(f'Published episode or video changed on {page}')
    number = delivery.number if delivery else resolved[1]
    if player is not None and player[2] is None and number != 1:
        raise ValueError('The series player URL refers to episode 1')
    if entry and entry['episodeNumber'] != number:
        raise ValueError(f'Published episode number changed for {item_id}')
    listed, urls = episode_sources(resolved, item_id, number, delivery,
                                   public_id=entry.get('publicId') if entry else None)
    if media not in urls:
        raise ValueError(f'Published media changed on {page}')
    with media_snapshot(media) as path:
        if any(episode.get(key) != value for key, value in fingerprint(path).items()):
            raise ValueError(f'Media bytes changed on {page}')
        measured, width, height, codec = check_file(path, episode['sha256'], deep=verify_web)
        if verify_web and codec == 'avc1':
            verify_seek_ranges(media, path)
    for mirror in episode.get('mirrors', []):
        if mirror not in urls:
            raise ValueError(f'Unlisted mirror on {page}')
        with media_snapshot(mirror) as path:
            if (fingerprint(path)['sha256'] != episode['sha256'] or
                    delivery and delivery.hashes.get(mirror, episode['sha256']) != episode['sha256']):
                raise ValueError(f'Mirror bytes changed on {page}')
            if verify_web and codec == 'avc1':
                verify_seek_ranges(mirror, path)
    if verify_web and codec == 'avc1':
        for url in [media, *episode.get('mirrors', [])]:
            fetch_https(url, limit=1, timeout=15, browser_range_size=episode['bytes'])
    sizes = set()
    checked_urls = {media, *episode.get('mirrors', [])}
    for encoding in episode.get('encodings', []):
        url = encoding['url']
        if url not in urls:
            raise ValueError(f'Unlisted encoding on {page}')
        if url == media:
            fields = {'sha256': episode['sha256'], 'bytes': episode['bytes']}
            w, h = width, height
        else:
            with media_snapshot(url) as path:
                fields = fingerprint(path)
                duration, w, h, tag = check_file(path, fields['sha256'], deep=verify_web)
                if verify_web and tag == 'avc1':
                    verify_seek_ranges(url, path)
                if (abs(duration - measured) > 250 or (tag != 'avc1' and tag not in COMPATIBILITY_CODECS)
                        or (abs(duration - listed) <= 1000) != (abs(measured - listed) <= 1000)):
                    raise ValueError(f'Non-interchangeable encoding on {page}')
            if verify_web and tag == 'avc1':
                fetch_https(url, limit=1, timeout=15, browser_range_size=fields['bytes'])
        if (w, h) in sizes or encoding != {'url': url, 'width': w, 'height': h, **fields}:
            raise ValueError(f'Encoding dimensions or bytes changed on {page}')
        sizes.add((w, h))
        checked_urls.add(url)
    if sizes and (len(sizes) < 2 or media not in {e['url'] for e in episode['encodings']}):
        raise ValueError(f'Invalid default encoding on {page}')
    if abs(measured - episode['durationMs']) > 250 or listed != episode['listedMs']:
        raise ValueError(f'Media duration changed on {page}')
    full = listed > 0 and abs(listed - measured) <= 1000
    if delivery:
        if not full or abs(measured - delivery.duration_ms) > 1000:
            raise ValueError(f'Incomplete publisher episode on {page}')
        for file in [episode, *episode.get('encodings', [])]:
            if delivery.hashes.get(file['url'], file['sha256']) != file['sha256']:
                raise ValueError(f'Publisher file digest changed on {page}')
    sizes.add((width, height))
    missing_sizes = set()
    for url in urls:
        if url in checked_urls:
            continue
        with media_snapshot(url) as path:
            actual, w, h, _ = video_track(path)
            if delivery and url in delivery.hashes:
                if fingerprint(path)['sha256'] != delivery.hashes[url] or abs(actual - delivery.duration_ms) > 1000:
                    raise ValueError(f'Publisher file differs on {page}')
                if (w, h) not in sizes:
                    missing_sizes.add((w, h))
            if abs(actual - measured) <= 250 and (listed > 0 and abs(actual - listed) <= 1000) == full and (w, h) not in sizes:
                decode_end(path, actual)
                missing_sizes.add((w, h))
    expected = f'第{number}集' + ('' if full else f' · {round(measured / 1000)} 秒片段')
    if episode['title'] != expected:
        raise ValueError(f'Incorrect preview label on {page}')
    return {'series_id': series, 'episode_id': item_id, 'episode_number': number, 'measured_ms': measured,
            'listed_ms': listed, 'width': width, 'height': height, 'codec_tag': codec, 'full': full,
            'full_hd': full and any(min(w, h) >= 1080 and max(w, h) >= 1920 for w, h in sizes),
            'verified_sizes': sorted(sizes), 'missing_published_sizes': sorted(missing_sizes),
            'bytes': episode['bytes'], 'sha256': episode['sha256']}


def complete_series(tracks, count):
    if len(tracks) != count or not all(track['full_hd'] and not track['missing_published_sizes'] for track in tracks):
        return False
    return sorted(track['episode_number'] for track in tracks) == list(range(1, count + 1))


def probe_public(page):
    page = canonical_public_page(page)
    match = PLAYER_PAGE.fullmatch(page or '')
    if match is None:
        raise ValueError('Expected a public hongguoduanju.com player page')
    series_id, key = match.groups()
    document = publication(page)
    if document.http_status != 200:
        raise ValueError(f'Player page returned HTTP {document.http_status}: {page}')
    video = published_video(document, series_id, page, include_metadata=True)
    if video is None:
        detail = public_season(f'{HONGGUO}/detail?series_id={series_id}')
        entry = next((entry for entry in (detail or {}).get('episode', [])
                      if entry['url'] == page or entry['publicId'] == key), None)
        if entry is None:
            raise ValueError(f'No verifiable episode is listed for {page}')
        video = entry['publicId'], entry['episodeNumber'], {}
    item, number, metadata = video
    listed = listed_ms(metadata)
    files = []
    for url in public_encodings(metadata, item):
        with media_snapshot(url) as path:
            actual, width, height, codec = video_track(path)
            decode_end(path, actual)
            files.append({'url': url, 'width': width, 'height': height, 'codec_tag': codec,
                          'measured_ms': actual, 'full': listed > 0 and abs(actual - listed) <= 1000,
                          **fingerprint(path)})
    return {'series_id': series_id, 'public_episode_id': item, 'episode_number': number, 'page': page,
            'listed_ms': listed, 'public_media_listed': bool(files), 'files': files}


def probe_season(detail):
    detail = canonical_public_page(detail)
    match = DETAIL_PAGE.fullmatch(detail or '')
    if match is None:
        raise ValueError('Expected a public hongguoduanju.com detail page')
    season = public_season(detail)
    if season is None:
        raise ValueError('No verifiable season metadata is listed on the detail page')
    series_id = match[1]

    def inspect(entry):
        page, key, number = entry['url'], entry['publicId'], entry['episodeNumber']
        document = publication(page)
        resolved = published_video(document, series_id, page, include_metadata=True)
        if resolved and resolved[:2] != (key, number):
            raise ValueError(f'Public player disagrees with {detail} for episode {number}')
        video = resolved[2] if resolved else {}
        return {'episode_number': number, 'public_episode_id': key, 'page': page, 'http_status': document.http_status,
                'listed_ms': listed_ms(video), 'public_mp4s': public_encodings(video, key)}

    with ThreadPoolExecutor(max_workers=4) as pool:
        episodes = list(pool.map(inspect, season['episode']))
    return {'series_id': series_id, 'declared_episodes': season['numberOfEpisodes'],
            'listed_entries': season['listed_count'], 'numeric_episode_ids': season['numeric_ids'],
            'episodes': episodes}


def probe_url(url):
    page = canonical_public_page(url)
    if page is None:
        raise ValueError('Expected a public HTTPS URL for the Hongguo home, ranking, detail or player page')
    if DETAIL_PAGE.fullmatch(page):
        return probe_season(page)
    if PLAYER_PAGE.fullmatch(page):
        return probe_public(page)
    if RANK_PAGE.fullmatch(page):
        return published_rank(page)
    document = publication(page)
    if document.http_status != 200 or not document.rank_links:
        raise ValueError(f'No verifiable ranking links on the Hongguo home page (HTTP {document.http_status})')
    return {'page': page, 'rank_pages': sorted(document.rank_links)}


def read_catalogs():
    catalogs = {p.stem for p in ROOT.glob('*.json')}
    if catalogs != set(RANKS):
        raise ValueError(f'Expected catalog files {sorted(RANKS)}, found {sorted(catalogs)} in {ROOT}')
    return {category: json.loads((ROOT / f'{category}.json').read_bytes())['dramas'] for category in RANKS}


def require_full_inventory(catalogs):
    errors = []
    for category, dramas in catalogs.items():
        if not dramas:
            errors.append(f'{category}: empty catalog')
        for drama in dramas:
            ids = drama['published_ids']
            episodes = drama['episodes']
            actual = {e['id'] for e in episodes}
            required = set(ids)
            if (not ids or len(ids) != drama['episode_count'] or len(required) != len(ids)
                    or len(actual) != len(episodes) or actual - required):
                errors.append(f'{category}/{drama["id"]}: invalid episode inventory')
                continue
            missing = len(required - actual)
            incomplete = sum(not has_full_file(e) for e in episodes)
            if missing or incomplete:
                errors.append(f'{category}/{drama["id"]}: {missing} missing, {incomplete} without full media')
            owners = {}
            for episode in episodes:
                if has_full_file(episode):
                    for file in [episode, *episode.get('encodings', [])]:
                        prior = owners.setdefault(file['sha256'], episode['id'])
                        if prior != episode['id']:
                            errors.append(f'{category}/{drama["id"]}: episodes {prior} and {episode["id"]} share media')
    if errors:
        raise ValueError('Import complete episode media before verification:\n' + '\n'.join(errors))


def verification_plan(catalogs):
    shards = [f'{category}-{start}' for category, dramas in catalogs.items()
              for start in range(0, sum(len(drama['episodes']) for drama in dramas), EPISODES_PER_SHARD)]
    if not 1 <= len(shards) <= 256:
        raise ValueError(f'Source verification requires 1–256 shards, got {len(shards)}')
    return shards


def verify_catalogs(catalogs, feed, report, summary, *, strict=False, shard=None):
    missing = []
    offset = 0
    if shard is not None:
        if shard not in verification_plan(catalogs):
            raise ValueError(f'Unknown source shard: {shard}')
        category, start = shard.rsplit('-', 1)
        offset = int(start)
        catalogs = {category: catalogs[category]}

    with ThreadPoolExecutor(max_workers=4) as pool:
        for category, dramas in catalogs.items():
            records = [(d['id'], e) for d in dramas for e in d['episodes']]
            if shard is not None:
                records = records[offset:offset + EPISODES_PER_SHARD]
                selected = {series for series, _ in records}
                dramas = [drama for drama in dramas if drama['id'] in selected]
            if not records:
                raise ValueError(f'{category} has no media')
            detail_pages = [f'{HONGGUO}/detail?series_id={d["id"]}' for d in dramas]
            seasons = list(pool.map(lambda page: published_series(page, feed), detail_pages))
            public_episodes = {}
            for drama, season in zip(dramas, seasons):
                count = (season or {}).get('numberOfEpisodes')
                if type(count) is not int or count < 1 or drama.get('episode_count') != count:
                    raise ValueError(f'Invalid or stale episode count for {drama["id"]}')
                if drama.get('published_ids') != season['published_ids']:
                    raise ValueError(f'Stale episode identity or order for {drama["id"]}')
                ids = season['published_ids']
                public_episodes[drama['id']] = {ids[e['episodeNumber'] - 1]: e for e in season['episode']}

            def verify(record):
                try:
                    return check(record, feed, public_episodes, verify_web=strict)
                except (ValueError, OSError, subprocess.SubprocessError) as error:
                    raise ValueError(f'{record[0]}/{record[1]["id"]}: {error}') from None

            tracks = []
            report[category] = tracks
            try:
                tracks.extend(pool.map(verify, records))
            except Exception:
                pool.shutdown(cancel_futures=True)
                raise
            complete = 0
            by_series = {d['id']: [] for d in dramas}
            for track in tracks:
                by_series[track['series_id']].append(track)
            for drama, season in zip(dramas, seasons):
                count = season['numberOfEpisodes']
                series_tracks = by_series[drama['id']]
                ids = season['published_ids']
                if any(not 1 <= t['episode_number'] <= count or ids[t['episode_number']-1] != t['episode_id']
                       for t in series_tracks):
                    raise ValueError(f'Stale episode identity or order for {drama["id"]}')
                complete += complete_series(series_tracks, count)
                for t in series_tracks:
                    t['listed_episodes'] = count
            full = sum(track['full'] for track in tracks)
            full_hd = sum(track['full_hd'] for track in tracks)
            series_coverage = '—' if shard else f'{complete}/{len(dramas)}'
            summary.append(f'| {shard or category} | {len(records)} | {full} | {full_hd} | {series_coverage} |')
            print(f'{shard or category}: {len(records)} verified, {full} full episodes, {full_hd} at full HD', flush=True)
            if ((shard is None and complete != len(dramas)) or full_hd != len(records)
                    or any(t['missing_published_sizes'] for t in tracks)):
                missing.append(category)
            for track in tracks:
                if track['missing_published_sizes']:
                    print(f"Episode {track['episode_id']}: missing published resolutions {track['missing_published_sizes']}")
            if full_hd != len(records):
                first = next(t for t in tracks if not t['full_hd'])
                print(f"Episode {first['episode_id']}: decoded {first['width']}x{first['height']}, "
                      f"{first['measured_ms']} ms of {first['listed_ms']} ms listed", flush=True)
    return missing


def main():
    parser = argparse.ArgumentParser()
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--require-episodes', action='store_true')
    mode.add_argument('--plan', action='store_true', help='Check catalog coverage and emit CI shards and feed digest')
    mode.add_argument('--probe-public', metavar='PLAYER_URL', help='Measure MP4s listed by one public player page')
    mode.add_argument('--probe-season', metavar='DETAIL_URL', help='Inspect public episode links and listed MP4s')
    mode.add_argument('--probe-url', metavar='URL', help='Inspect a Hongguo home, ranking, detail or player page')
    parser.add_argument('--shard', help='Verify one shard from --plan')
    parser.add_argument('--feed-sha256', help='Require the feed snapshot selected by --plan')
    parser.add_argument('--series', metavar='SERIES_ID', help='Verify one full season independently of the release gate')
    parser.add_argument('--report', type=Path, help='Write verified catalogs and any failure as JSON')
    args = parser.parse_args()
    if (args.shard or args.feed_sha256) and not args.require_episodes:
        parser.error('--shard and --feed-sha256 require --require-episodes')
    if args.series is not None and (not args.require_episodes or args.shard or args.feed_sha256):
        parser.error('--series requires --require-episodes and is independent of the release shards')
    probes = ((args.probe_url, probe_url), (args.probe_public, probe_public), (args.probe_season, probe_season))
    diagnostic = next(((url, inspect) for url, inspect in probes if url is not None), None)
    report = {}
    summary = ['| Catalog | Files checked | Duration matched | Full 1080p | Complete series |',
               '| --- | ---: | ---: | ---: | ---: |']
    try:
        if diagnostic:
            url, inspect = diagnostic
            report.update(inspect(url))
            print(json.dumps(report, indent=2))
            return
        catalogs = read_catalogs()
        if args.series is not None:
            category, title = find_catalog_title(catalogs, args.series)
            catalogs = {category: [title]}
        feed_url = os.environ.get('SABLEEN_PUBLISHER_FEED')
        if args.require_episodes or args.plan:
            try:
                require_full_inventory(catalogs)
            except ValueError as error:
                if not feed_url:
                    raise ValueError(f'{error}\nSABLEEN_PUBLISHER_FEED is unset. Import the authorized full-episode '
                                     'manifest before running source verification.') from None
                raise
        payload = download_feed(feed_url) if feed_url else b''
        feed_hash = hashlib.sha256(payload).hexdigest()
        if args.feed_sha256 and args.feed_sha256 != feed_hash:
            raise ValueError('Publisher feed changed after source planning')
        feed = parse_feed(payload) if feed_url else {}
        if args.plan:
            report.update(shards=verification_plan(catalogs), feed_sha256=feed_hash)
            print(json.dumps(report, separators=(',', ':')))
            return
        missing = verify_catalogs(catalogs, feed, report, summary, strict=args.require_episodes, shard=args.shard)
        if args.require_episodes and missing:
            raise ValueError('Full-length 1080p or published resolution coverage incomplete for: ' + ', '.join(missing))
    except (ValueError, OSError, subprocess.SubprocessError) as error:
        report['error'] = str(error)
        summary.extend(['', f'Source verification failed: {error}'])
        raise SystemExit(str(error)) from error
    finally:
        if args.report:
            args.report.write_text(json.dumps(report, indent=2) + '\n', encoding='utf-8')
        if (diagnostic is None and (not args.plan or 'error' in report)
                and (path := os.getenv('GITHUB_STEP_SUMMARY'))):
            with open(path, 'a', encoding='utf-8') as f:
                f.write('\n'.join(summary) + '\n')


if __name__ == '__main__':
    main()
