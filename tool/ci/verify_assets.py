import sys
import json
import hashlib
from pathlib import Path
from zipfile import ZipFile

from check_flickreels import ASSET, SOURCES, catalog_inputs, validate_catalog

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from publisher_feed import catalog_inventory
from refresh_catalogs import GUEST_PAGES, PLAYER_PAGE


def verify_guest_pages():
    data = json.loads(GUEST_PAGES.read_bytes())
    inventory = {series['seriesId']: series['episodeIds'] for series in catalog_inventory()}
    if data.get('version') != 1 or data['series'].keys() != inventory.keys():
        raise ValueError('Hongguo guest pages do not match the catalog')
    for series, pages in data['series'].items():
        ids = inventory[series]
        if len(set(pages.values())) != len(pages) or not pages.keys() <= set(ids):
            raise ValueError(f'Duplicate or unknown guest page for {series}')
        for episode, url in pages.items():
            match = PLAYER_PAGE.fullmatch(url)
            if not match or match[1] != series or (match[2] is None and episode != ids[0]):
                raise ValueError(f'Incorrect guest player page for {series}/{episode}')


def main():
    target = Path(sys.argv[1])
    sources = sorted(Path('assets/catalogs').glob('*.json')) + sorted(Path('assets/posters').glob('*.webp'))
    expected = {f'assets/catalogs/{name}.json' for name in ('hongguo', 'comic')}
    validate_catalog(json.loads(ASSET.read_bytes()), *catalog_inputs())
    verify_guest_pages()
    for file in (ASSET, SOURCES, GUEST_PAGES.relative_to(Path.cwd())):
        sources.append(file)
        expected.add(file.as_posix())
    index = Path('assets/renditions/index.json')
    sources.extend([index, *index.parent.glob('*.mp4')])
    expected.add(index.as_posix())
    catalog_hashes = set()
    for category in ('hongguo', 'comic'):
        for title in json.loads(Path(f'assets/catalogs/{category}.json').read_bytes())['dramas']:
            first = title['published_ids'][0] if title.get('published_ids') else title['episodes'][0]['id']
            expected.add(f"assets/posters/{category}-{first}.webp")
            catalog_hashes.update(file['sha256'] for e in title['episodes'] for file in [e, *e.get('encodings', [])])
    for source_hash, rendition in json.loads(index.read_bytes()).items():
        f = index.parent / (rendition['sha256'] + '.mp4')
        if source_hash not in catalog_hashes or f.stat().st_size != rendition['bytes']:
            raise ValueError(f'Unmatched rendition: {f}')
        with f.open('rb') as stream:
            if hashlib.file_digest(stream, 'sha256').hexdigest() != rendition['sha256']:
                raise ValueError(f'Invalid rendition: {f}')
        expected.add(f.as_posix())
    if {source.as_posix() for source in sources} != expected:
        raise ValueError('Source catalog and posters do not match')
    if target.suffix == '.apk':
        with ZipFile(target) as apk:
            prefix = 'assets/flutter_assets/'
            actual = {name[len(prefix):] for name in apk.namelist() if not name.endswith('/') and
                       name.startswith(tuple(prefix + 'assets/' + sub + '/' for sub in ('catalogs', 'posters', 'renditions', 'publishers')))}
            if actual != expected:
                raise ValueError('APK contains stale or missing catalog assets')
            for source in sources:
                if apk.read('assets/flutter_assets/' + source.as_posix()) != source.read_bytes():
                    raise ValueError(source)
            for abi in ('arm64-v8a', 'armeabi-v7a', 'x86_64'):
                for name in ('libapp.so', 'libflutter.so', 'librust_lib_sableen.so', 'libmpv.so'):
                    if apk.getinfo(f'lib/{abi}/{name}').file_size == 0:
                        raise ValueError(f'{abi}/{name}')
    else:
        actual = {p.relative_to(target).as_posix() for sub in ('catalogs', 'posters', 'renditions', 'publishers')
                  for p in (target / 'assets' / sub).rglob('*') if p.is_file()}
        if actual != expected:
            raise ValueError('Package contains stale or missing catalog assets')
        for source in sources:
            if (target / source).read_bytes() != source.read_bytes():
                raise ValueError(source)
    print(f'Verified {len(sources)} bundled catalog and poster files in {target}')


if __name__ == '__main__':
    main()
