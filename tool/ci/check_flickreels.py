"""Measure the segments offered by the distributor's public episode pages."""
import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
from html.parser import HTMLParser
from http.client import HTTPException
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import time
from urllib.parse import quote, urljoin, urlsplit
from urllib.error import HTTPError
from urllib.request import HTTPRedirectHandler, Request, build_opener

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from source_http import public_url


CDN = 'zshipricf.farsunpteltd.net'
ASSET = Path('assets/publishers/flickreels.json')
SOURCES = ASSET.with_name('flickreels-sources.json')


class VideoObject(HTMLParser):
    def __init__(self):
        super().__init__()
        self.ld = False
        self.videos = []

    @property
    def video(self):
        return self.videos[-1] if self.videos else None

    def handle_starttag(self, tag, attrs):
        if tag == 'script':
            self.ld = dict(attrs).get('type') == 'application/ld+json'

    def handle_endtag(self, tag):
        if tag == 'script':
            self.ld = False

    def handle_data(self, text):
        if self.ld:
            try:
                obj = json.loads(text)
            except json.JSONDecodeError:
                return
            if isinstance(obj, dict) and obj.get('@type') == 'VideoObject':
                self.videos.append(obj)


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def get(url, limit):
    if not public_url(url) or urlsplit(url).netloc not in ('www.flickreels.net', CDN):
        raise ValueError('Unexpected publisher address')
    opener = build_opener(NoRedirect())
    for attempt in range(3):
        try:
            deadline = time.monotonic() + 30
            request = Request(url, headers={'User-Agent': 'Sableen/1.0.2', 'Accept-Encoding': 'identity'})
            with opener.open(request, timeout=12) as response:
                if response.status != 200:
                    raise ValueError(f'Publisher request failed (HTTP {response.status})')
                data = bytearray()
                while len(data) <= limit:
                    if time.monotonic() >= deadline:
                        raise TimeoutError('Publisher response timed out')
                    chunk = response.read1(min(256 << 10, limit + 1 - len(data)))
                    if not chunk:
                        break
                    data.extend(chunk)
                if not 0 < len(data) <= limit:
                    raise ValueError('Invalid publisher response size')
                if response.length not in (None, 0):
                    raise TimeoutError('Publisher response ended before its declared length')
                return data
        except HTTPError as error:
            error.close()
            if attempt == 2 or error.code not in (404, 408, 429, 500, 502, 503, 504):
                raise ValueError(f'Publisher request failed (HTTP {error.code})') from None
        except (OSError, HTTPException) as error:
            if attempt == 2:
                raise ValueError(f'Publisher transfer failed ({type(error).__name__})') from None
        time.sleep(2 ** attempt)


def media_url(url, suffix):
    if not public_url(url):
        return False
    address = urlsplit(url)
    return address.netloc == CDN and address.path.startswith('/playlet-hls/') and address.path.endswith(suffix)


def episode_page(source, number):
    return quote(source['pageBase'], safe=':/-') + str(number)


def public_stream(source, number):
    page = episode_page(source, number)
    parser = VideoObject()
    parser.feed(get(page, 2 << 20).decode())
    matches = set()
    name = source['episodeName'].format(n=number)
    for video in parser.videos:
        title, url, duration = (video.get(k) for k in ('name', 'contentUrl', 'duration'))
        if not isinstance(title, str) or ' '.join(title.split()) != name or not media_url(url, '.m3u8'):
            continue
        clock = re.fullmatch(r'PT(?:(\d{1,4})M)?(?:(\d{1,2})S)?', duration if isinstance(duration, str) else '')
        if clock:
            seconds = 60 * int(clock[1] or 0) + int(clock[2] or 0)
            if seconds > 0:
                matches.add((url, seconds * 1000))
    if len(matches) != 1:
        raise ValueError(f'Expected one complete public stream for episode {number}')
    return matches.pop()


def parse_segments(text, url):
    lines = text.strip().splitlines()
    if len(lines) < 4 or lines[0] != '#EXTM3U' or lines[-1] != '#EXT-X-ENDLIST':
        raise ValueError('Expected a complete continuous transport stream')
    segments, paths = [], set()
    pending = None
    seconds = 0.0
    for line in lines[1:-1]:
        if not line:
            continue
        if not segments and pending is None and re.fullmatch(r'#EXT-X-(VERSION|TARGETDURATION|MEDIA-SEQUENCE):\d+', line):
            continue
        if line.startswith('#'):
            clock = re.fullmatch(r'#EXTINF:(\d+(?:\.\d+)?),[^\r\n]*', line)
            if pending is not None or not clock or not 0 < float(clock[1]) < float('inf'):
                raise ValueError('Unsupported publisher playlist tag')
            pending = float(clock[1])
            continue
        if pending is None or re.search(r'[\x00-\x20\x7f\\]', line):
            raise ValueError('Missing segment duration or invalid URL')
        segment = urljoin(url, line)
        path = urlsplit(segment).path
        if not media_url(segment, '.ts') or path in paths or len(segments) >= 512:
            raise ValueError('Invalid media segment')
        segments.append(segment)
        paths.add(path)
        seconds += pending
        pending = None
    if pending is not None or not segments:
        raise ValueError('Incomplete segment list')
    return segments, round(seconds * 1000)


def measure(source, number, episode_id, workers):
    page = episode_page(source, number)
    url, listed = public_stream(source, number)
    segments, playlist_ms = parse_segments(get(url, 256 << 10).decode(), url)
    if abs(playlist_ms - listed) > 1000:
        raise ValueError(f'Playlist for episode {number} has a different duration')
    with tempfile.TemporaryDirectory() as tmp:
        target = Path(tmp) / 'episode.ts'
        with target.open('wb') as stream:
            for data in workers.map(lambda s: get(s, 32 << 20), segments):
                if len(data) % 188 or data[:1] != b'G':
                    raise ValueError('Invalid MPEG-TS segment')
                stream.write(data)
        probe = subprocess.check_output([
            os.environ.get('SABLEEN_FFPROBE', 'ffprobe'), '-v', 'error', '-select_streams', 'v:0',
            '-show_entries', 'stream=codec_name,width,height,duration', '-of', 'json', str(target),
        ], timeout=30)
        info = json.loads(probe)['streams'][0]
        ms = round(float(info['duration']) * 1000)
        if (info['codec_name'] != 'h264' or (info['width'], info['height']) != (1080, 1920)
                or abs(ms - listed) > 1000 or abs(ms - playlist_ms) > 1000):
            raise ValueError(f'Episode {number} has a different cut or codec')
        subprocess.run([
            os.environ.get('SABLEEN_FFMPEG', 'ffmpeg'), '-nostdin', '-v', 'error', '-xerror',
            '-err_detect', 'explode', '-i', str(target), '-map', '0:v:0', '-map', '0:a:0', '-f', 'null', '-',
        ], check=True, timeout=180)
        with target.open('rb') as stream:
            digest = hashlib.file_digest(stream, 'sha256').hexdigest()
        return {'id': episode_id, 'title': f'第{number}集', 'url': page, 'bytes': target.stat().st_size,
                'sha256': digest, 'durationMs': ms, 'listedMs': listed}


def catalog_inputs():
    originals = {d['id']: d for p in Path('assets/catalogs').glob('*.json')
                 for d in json.loads(p.read_bytes())['dramas']}
    sources = json.loads(SOURCES.read_bytes())
    reserved = set()
    for source in sources:
        original = originals.get(source['catalogId'])
        edition = source['editionId']
        count, through = source['episodeCount'], source['through']
        if (original is None or edition in reserved or (edition != source['catalogId'] and edition in originals)
                or not re.fullmatch(r'[a-z0-9-]{1,64}', edition)
                or type(count) is not int or type(through) is not int or not 1 <= through <= count <= 2000
                or not re.fullmatch(r'https://www\.flickreels\.net/(?:tc/)?playlist/[^/?#]+/\d+/episode-', source['pageBase'])
                or not public_url(episode_page(source, 1))
                or source['episodeName'].count('{n}') != 1
                or re.search(r'[{}]', source['episodeName'].replace('{n}', ''))
                or (edition == source['catalogId'] and len(original['published_ids']) != count)):
            raise ValueError(f'Invalid publisher source {edition}')
        reserved.add(edition)
    return originals, sources


def edition_record(source, original, episodes):
    edition = source['editionId']
    record = {'id': edition, 'title': original['title'], 'tags': original['tags'], 'episodes': episodes}
    if edition != original['id']:
        count = source['episodeCount']
        record.update(episode_count=count, published_ids=[f'{edition}-{n}' for n in range(1, count + 1)])
        if original.get('series_group'):
            record.update(series_group=original['series_group'], season_number=original['season_number'])
    return record


def validate_catalog(catalog, originals, sources):
    if (type(catalog.get('version')) is not int or catalog['version'] != 1 or
            [d['id'] for d in catalog['dramas']] != [s['editionId'] for s in sources]):
        raise ValueError('Publisher sources and media editions differ')
    hashes = set()
    for source, drama in zip(sources, catalog['dramas']):
        original = originals[source['catalogId']]
        episodes = drama['episodes']
        if drama != edition_record(source, original, episodes) or len(episodes) != source['through']:
            raise ValueError(f'Publisher coverage differs for {drama["id"]}')
        ids = drama.get('published_ids', original['published_ids'])
        for number, (episode, eid) in enumerate(zip(episodes, ids), 1):
            size, actual, listed, digest = (episode.get(k) for k in ('bytes', 'durationMs', 'listedMs', 'sha256'))
            if (set(episode) != {'id', 'title', 'url', 'bytes', 'durationMs', 'listedMs', 'sha256'}
                    or episode.get('id') != eid or episode.get('title') != f'第{number}集'
                    or episode.get('url') != episode_page(source, number)
                    or type(size) is not int or size <= 0 or size % 188
                    or type(actual) is not int or type(listed) is not int or not (actual > 0 and listed > 0)
                    or abs(actual - listed) > 1000 or not isinstance(digest, str)
                    or not re.fullmatch('[0-9a-f]{64}', digest)
                    or digest in hashes):
                raise ValueError(f'Invalid publisher media for {drama["id"]}/{number}')
            hashes.add(digest)


def write_json(path, data):
    with tempfile.NamedTemporaryFile(mode='w', encoding='utf-8', dir=path.parent, delete=False) as output:
        json.dump(data, output, ensure_ascii=False, indent=2)
        output.write('\n')
    temp = Path(output.name)
    try:
        temp.replace(path)
    finally:
        temp.unlink(missing_ok=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--refresh', action='store_true')
    mode.add_argument('--check-catalog', action='store_true', help='Validate the bundled records without network requests')
    parser.add_argument('--series', help='Verify a single catalog title')
    parser.add_argument('--through', type=int, help='Measure through this episode of the selected series')
    parser.add_argument('--episode', type=int, action='append', help='Verify a selected episode, repeatable with --series')
    parser.add_argument('--report', type=Path, help='Write byte, duration and digest comparison after each episode')
    args = parser.parse_args()
    originals, sources = catalog_inputs()
    catalog = json.loads(ASSET.read_bytes()) if ASSET.exists() else {'version': 1, 'dramas': []}
    if not args.refresh:
        validate_catalog(catalog, originals, sources)
    if args.check_catalog:
        return
    if args.through is not None and not args.series:
        args.series = sources[0]['catalogId']
    if args.episode and (not args.series or args.through is not None or args.refresh):
        parser.error('--episode requires --series and verifies the bundled episode without changing it')
    if args.series and all(s['catalogId'] != args.series for s in sources):
        parser.error('Unknown publisher series')
    saved = {d['id']: d for d in catalog['dramas']}
    report = {'complete': False, 'episodes': []}
    if args.report:
        write_json(args.report, report)
    with ThreadPoolExecutor(8) as segments, ThreadPoolExecutor(2) as measurements:
        for source in sources:
            if args.series and source['catalogId'] != args.series:
                continue
            original = originals[source['catalogId']]
            edition = source['editionId']
            through = args.through if args.through is not None else source['through']
            if not 1 <= through <= source['through'] or (args.refresh and through != source['through']):
                parser.error('Set the intended coverage in flickreels-sources.json before refreshing')
            numbers = sorted(set(args.episode or range(1, through + 1)))
            if any(not 1 <= n <= through for n in numbers):
                parser.error('Requested episode is outside bundled coverage')
            record = edition_record(source, original, [])
            ids = record.get('published_ids', original['published_ids'])
            measured = {}
            pending = {measurements.submit(measure, source, n, ids[n - 1], segments): n for n in numbers}
            for future in as_completed(pending):
                number = pending[future]
                result = {'edition': edition, 'episode': number}
                try:
                    current = future.result()
                    measured[number] = current
                    result.update(current)
                    if not args.refresh and current != saved[edition]['episodes'][number - 1]:
                        raise ValueError('Published media differs from the bundled record')
                    print(f'{edition}/{number}: decoded {current["durationMs"]} ms, SHA-256 {current["sha256"]}', flush=True)
                except (OSError, ValueError, KeyError, IndexError, subprocess.SubprocessError) as error:
                    result['error'] = str(error)
                    print(f'{edition}/{number}: {error}', file=sys.stderr, flush=True)
                report['episodes'].append(result)
                if args.report:
                    write_json(args.report, report)
            if args.refresh and len(measured) == len(numbers):
                record['episodes'] = [measured[n] for n in numbers]
                saved[edition] = record
    if any('error' in r for r in report['episodes']):
        raise SystemExit('Publisher stream verification failed')
    if args.refresh:
        updated = {'version': 1, 'dramas': [saved[s['editionId']] for s in sources]}
        validate_catalog(updated, originals, sources)
        write_json(ASSET, updated)
    if args.report:
        report['complete'] = True
        write_json(args.report, report)


if __name__ == '__main__':
    main()
