"""Measure the anonymously published media for every bundled title, including previews."""
import argparse
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone
import json
from pathlib import Path
import subprocess

from check_streams import (HONGGUO, decode_complete, fingerprint, listed_ms, media_snapshot, public_encodings,
                           public_season, publication, published_video, read_catalogs, verify_seek_ranges, video_track)
from refresh_catalogs import has_full_file, save


PROBE_ERRORS = (OSError, ValueError, subprocess.SubprocessError)


def inspect_file(url, listed):
    result = {'url': url}
    try:
        with media_snapshot(url) as path:
            duration, width, height, codec = video_track(path)
            result.update(fingerprint(path), measured_ms=duration, width=width, height=height, codec=codec,
                          matches_duration=listed > 0 and abs(listed - duration) <= 1000)
            result['decoded_frames'] = decode_complete(path, duration)
            result['range_offsets'] = verify_seek_ranges(url, path)
    except PROBE_ERRORS as error:
        result['error'] = str(error)
    return result


def inspect_title(drama):
    series = drama['id']
    episodes = []
    result = {'id': series, 'title': drama['title'], 'catalog_count': drama['episode_count'], 'episodes': episodes}
    try:
        season = public_season(f'{HONGGUO}/detail?series_id={series}')
        if season is None:
            raise ValueError('Missing public season')
        result['published_count'] = season['numberOfEpisodes']
        for entry in season['episode']:
            page = entry['url']
            row = {'page': page, 'episode_number': entry['episodeNumber'], 'files': []}
            episodes.append(row)
            try:
                doc = publication(page)
                if doc.http_status != 200:
                    raise ValueError(f'Player returned HTTP {doc.http_status}')
                video = published_video(doc, series, page, include_metadata=True)
                if video is None:
                    if doc.public_video.get('available') is True:
                        raise ValueError('Published player metadata could not be verified')
                    continue
                key, number, metadata = video
                if (key, number) != (entry['publicId'], entry['episodeNumber']):
                    raise ValueError('Episode identity differs from the detail page')
                row['listed_ms'] = listed_ms(metadata)
                row['files'] = [inspect_file(url, row['listed_ms']) for url in public_encodings(metadata, key)]
            except PROBE_ERRORS as error:
                row['error'] = str(error)
    except PROBE_ERRORS as error:
        result['error'] = str(error)
    return result


def matching_previews(drama, show):
    records = {e['id']: e for e in drama['episodes']}
    for row in show['episodes']:
        number = row['episode_number']
        if not 1 <= number <= len(drama['published_ids']):
            continue
        record = records.get(drama['published_ids'][number - 1])
        if (record is None or has_full_file(record) or record.get('page') != row['page']
                or record.get('listedMs') != row.get('listed_ms') or record.get('encodings') or record.get('mirrors')):
            continue
        for file in row['files']:
            if ('range_offsets' in file and not file['matches_duration'] and file['codec'] == 'avc1'
                    and file['sha256'] == record.get('sha256') and file['bytes'] == record.get('bytes')
                    and abs(record['durationMs'] - file['measured_ms']) <= 250):
                yield record, file
                break


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--report', required=True, type=Path)
    parser.add_argument('--refresh-matching-previews', action='store_true',
                        help='Update preview URLs only for byte-identical verified files at the same episode position')
    args = parser.parse_args()
    catalogs = read_catalogs()
    titles = [drama for dramas in catalogs.values() for drama in dramas]
    with ThreadPoolExecutor(max_workers=4) as pool:
        shows = list(pool.map(inspect_title, titles))
    episodes = [e for show in shows for e in show['episodes']]
    files = [f for e in episodes for f in e['files']]
    errors = sum('error' in item for item in [*shows, *episodes, *files])
    matches = []
    for drama, show in zip(titles, shows):
        verified = list(matching_previews(drama, show))
        show['matched_preview_ids'] = [record['id'] for record, _ in verified]
        matches.extend(verified)
    summary = {'titles': len(shows), 'published_episodes': sum(s.get('published_count', 0) for s in shows),
               'public_player_pages': len(episodes), 'listed_files': len(files), 'matched_catalog_previews': len(matches),
               'decoded_files': sum('decoded_frames' in f for f in files),
               'verified_range_files': sum('range_offsets' in f for f in files),
               'full_episodes_observed': sum(any(f.get('matches_duration') and 'range_offsets' in f
                                                 for f in e['files']) for e in episodes), 'errors': errors}
    args.report.write_text(json.dumps({'observed_at': datetime.now(timezone.utc).isoformat(), 'summary': summary,
                                      'series': shows}, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
    print(json.dumps(summary))
    if args.refresh_matching_previews and not errors:
        for record, file in matches:
            record.update(url=file['url'], durationMs=file['measured_ms'])
        for category, dramas in catalogs.items():
            save(category, dramas)
    return int(errors > 0)


if __name__ == '__main__':
    raise SystemExit(main())
