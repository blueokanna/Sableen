"""Read an explicitly configured publisher feed of full episodes for guest playback."""
import argparse
from dataclasses import dataclass
import json
import os
from pathlib import Path
import re
import subprocess
from urllib.parse import urlsplit


ROOT = Path(__file__).resolve().parents[1] / 'assets' / 'catalogs'
RANKS = {'hongguo': 'hot-real-drama', 'comic': 'hot-comic-drama'}


@dataclass(frozen=True)
class PublishedFileSet:
    number: int
    duration_ms: int
    hashes: dict[str, str]


def public_url(url):
    if not isinstance(url, str) or not url.isascii() or re.search(r'[\x00-\x20\x7f\\#]', url):
        return False
    try:
        parsed = urlsplit(url)
        return (url.startswith('https://') and bool(parsed.hostname) and parsed.username is None
                and parsed.port != 0)
    except ValueError:
        return False


def unique_fields(pairs):
    fields = dict(pairs)
    if len(fields) != len(pairs):
        raise ValueError('Duplicate JSON field in publisher feed')
    return fields


def parse_feed(data):
    doc = json.loads(data, object_pairs_hook=unique_fields)
    if (not isinstance(doc, dict) or type(doc.get('version')) is not int or doc['version'] != 1
            or not isinstance(doc.get('episodes'), list) or not doc['episodes']):
        raise ValueError('Expected a version 1 publisher episode feed')
    shows = {}
    episode_numbers = {}
    for index, record in enumerate(doc['episodes'], start=1):
        if not isinstance(record, dict):
            raise ValueError(f'Publisher feed record {index} must be an object')
        series, item = record.get('seriesId'), record.get('episodeId')
        if not all(isinstance(v, str) and re.fullmatch(r'[0-9]+', v) for v in (series, item)):
            raise ValueError('Invalid publisher episode identity')
        number, duration = record.get('episodeNumber'), record.get('durationMs')
        if type(number) is not int or number < 1 or type(duration) is not int or not 0 < duration <= 0xffffffff:
            raise ValueError(f'Invalid publisher episode number or duration for {item}')
        if not isinstance(record.get('files'), list):
            raise ValueError(f'Expected an array of files for {item}')
        hashes = {}
        for media in record['files']:
            if not isinstance(media, dict):
                raise ValueError(f'Invalid publisher media record for {series}/{item}')
            url, digest = media.get('url'), media.get('sha256')
            if (not public_url(url) or not isinstance(digest, str)
                    or not re.fullmatch('[0-9a-f]{64}', digest) or url in hashes):
                raise ValueError(f'Invalid publisher media record for {item}')
            hashes[url] = digest
        episodes = shows.setdefault(series, {})
        if not hashes or item in episodes:
            raise ValueError(f'Empty or duplicate publisher episode {item}')
        numbers = episode_numbers.setdefault(series, set())
        if number in numbers:
            raise ValueError(f'Duplicate episode number {number} for series {series}')
        numbers.add(number)
        episodes[item] = PublishedFileSet(number, duration, hashes)
    return shows


def load_feed(url):
    if not url:
        return {}
    if not public_url(url):
        raise ValueError('Expected a public HTTPS publisher feed URL')
    try:
        result = subprocess.run(['curl', '--disable', '--silent', '--show-error', '--fail', '--proto', '=https',
                                 '--max-time', '60', '--max-filesize', str(64 << 20), '--', url],
                                capture_output=True, check=True, timeout=65)
    except subprocess.CalledProcessError as error:
        raise ValueError(f'Publisher feed download failed (curl exit {error.returncode})') from None
    except subprocess.TimeoutExpired:
        raise ValueError('Publisher feed download timed out') from None
    return parse_feed(result.stdout)


def catalog_inventory():
    return [
        {'category': category, 'seriesId': drama['id'], 'title': drama['title'],
         'episodeIds': drama['published_ids']}
        for category in RANKS
        for drama in json.loads((ROOT / f'{category}.json').read_bytes())['dramas']
    ]


def check_inventory(feed, inventory):
    expected = {series['seriesId']: series['episodeIds'] for series in inventory}
    errors = []
    for series, ids in expected.items():
        delivered = feed.get(series, {})
        missing = sum(item not in delivered for item in ids)
        new_ids = len(delivered.keys() - set(ids))
        wrong_order = sum(delivered[item].number != number for number, item in enumerate(ids, start=1)
                          if item in delivered)
        if missing or new_ids or wrong_order:
            errors.append(f'{series}: {missing} missing, {new_ids} outside the catalog, {wrong_order} out of order')
    unknown = feed.keys() - expected.keys()
    if unknown:
        errors.append(f'{len(unknown)} series outside the catalog')
    if errors:
        raise ValueError('Feed does not cover the catalog inventory:\n' + '\n'.join(errors))
    return sum(map(len, expected.values()))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest='command', required=True)
    export = commands.add_parser('inventory', help='Export the committed catalog IDs in episode order')
    export.add_argument('output', type=Path)
    check = commands.add_parser('check', help='Check complete feed coverage against the committed catalog')
    check.add_argument('url', nargs='?', default=os.environ.get('SABLEEN_PUBLISHER_FEED'))
    args = parser.parse_args()
    try:
        inventory = catalog_inventory()
        if args.command == 'inventory':
            data = json.dumps({'version': 1, 'series': inventory}, ensure_ascii=False, indent=2) + '\n'
            with args.output.open('x', encoding='utf-8') as stream:
                stream.write(data)
        else:
            if not args.url:
                raise ValueError('Set SABLEEN_PUBLISHER_FEED or pass the authorized HTTPS feed URL')
            count = check_inventory(load_feed(args.url), inventory)
            print(f'Feed covers {count} episode IDs in published order across {len(inventory)} series')
    except (ValueError, OSError) as error:
        raise SystemExit(str(error)) from None


if __name__ == '__main__':
    main()
