"""Stage the integrity-checked offline shell for the compiled Web app."""
import argparse
import base64
import hashlib
import json
from pathlib import Path


def stage_offline_shell(root):
    template = Path(__file__).with_name('offline_worker.js').read_text(encoding='utf8')
    index = root / 'index.html'
    html = index.read_text(encoding='utf8')
    marker = '<meta name="sableen-offline-worker" content="sableen-offline.js">'
    if marker not in html:
        if '</head>' not in html:
            raise ValueError('Web entry point has no HTML head')
        index.write_text(html.replace('</head>', marker + '\n</head>', 1), encoding='utf8')
    assets = []
    for file in sorted(root.rglob('*')):
        relative = file.relative_to(root).as_posix()
        if not file.is_file() or file.name.startswith('.') or file.suffix in ('.symbols', '.mp4'):
            continue
        if relative.split('/')[0] not in ('assets', 'canvaskit', 'icons', 'pkg') and relative not in (
                'index.html', 'flutter_bootstrap.js', 'sableen-stream.js', 'main.dart.js', 'favicon.png', 'manifest.json'):
            continue
        if relative.startswith('canvaskit/') and file.name not in ('canvaskit.js', 'canvaskit.wasm'):
            continue
        with file.open('rb') as source:
            digest = hashlib.file_digest(source, 'sha256').digest()
        assets.append((relative, 'sha256-' + base64.b64encode(digest).decode('ascii')))
    worker = template.replace('__SABLEEN_ASSETS__', json.dumps(assets, separators=(',', ':')))
    version = hashlib.sha256(worker.encode()).hexdigest()
    (root / 'sableen-offline.js').write_text(worker.replace('__SABLEEN_VERSION__', version), encoding='utf8')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('web_root', type=Path)
    root = parser.parse_args().web_root
    stage_offline_shell(root)


if __name__ == '__main__':
    main()
