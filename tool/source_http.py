from contextlib import nullcontext
import ipaddress
import json
from pathlib import Path
import re
import subprocess
import tempfile
from urllib.parse import urlsplit


def public_url(url):
    if (not isinstance(url, str) or len(url) > 4096 or not url.startswith('https://')
            or not url.isascii() or re.search(r'[\x00-\x20\x7f\\#]', url)):
        return False
    try:
        parsed = urlsplit(url)
        host = parsed.hostname
        if (not host or '%' in host or parsed.username is not None or parsed.port == 0
                or parsed.netloc.endswith(':')):
            return False
    except ValueError:
        return False
    try:
        address = ipaddress.ip_address(host)
    except ValueError:
        labels = host.split('.')
        return (len(labels) > 1 and len(host) <= 253 and labels[-1] not in {'local', 'localhost', 'internal'}
                and re.match('[a-z]', labels[-1]) is not None
                and all(re.fullmatch(r'[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?', label)
                        for label in labels))
    if isinstance(address, ipaddress.IPv6Address) and address.ipv4_mapped is not None:
        address = address.ipv4_mapped
    return address.is_global and not address.is_multicast


def fetch_https(url, *, limit, timeout, output=None, browser_range_size=None, byte_range=None):
    if not public_url(url):
        raise ValueError('Expected a public HTTPS source URL')
    command = ['curl', '--disable', '--globoff', '--silent', '--show-error', '--proto', '=https',
               '--connect-timeout', str(min(timeout, 10)), '--max-time', str(timeout),
               '--retry', '1', '--retry-max-time', str(timeout), '--max-filesize', str(limit)]
    metadata = '%{http_code}'
    if browser_range_size is not None:
        last = browser_range_size - 1
        byte_range = (last, last, browser_range_size)
        command.extend(['--header', 'Origin: https://sableen.invalid'])
    if byte_range is not None:
        first, last, total = byte_range
        if not 0 <= first <= last < total or last - first + 1 > limit:
            raise ValueError('Invalid requested byte range')
        command.extend(['--range', f'{first}-{last}'])
        metadata = '%{header_json}\n' + metadata
    command.extend(['--write-out', metadata])
    with tempfile.TemporaryDirectory() if output is None else nullcontext() as folder:
        path = Path(folder) / 'body' if output is None else output
        try:
            result = subprocess.run([*command, '--output', str(path), '--', url], capture_output=True,
                                    check=True, timeout=timeout * 2 + 5)
        except subprocess.CalledProcessError as error:
            raise ValueError(f'Source request failed (curl exit {error.returncode})') from None
        except subprocess.TimeoutExpired:
            raise ValueError('Source request timed out') from None
        size = path.stat().st_size if path.exists() else 0
        if size > limit:
            raise ValueError('Source response exceeded its size limit')
        body = path.read_bytes() if output is None and size else b''
    raw_headers, _, code = result.stdout.rpartition(b'\n')
    if not re.fullmatch(rb'[1-5]\d\d', code):
        raise ValueError('Source response has no valid HTTP status')
    status = int(code)
    if byte_range is not None:
        headers = json.loads(raw_headers)
        if (status != 206 or size != last - first + 1 or
                headers.get('content-range') != [f'bytes {first}-{last}/{total}']):
            raise ValueError('Media host returned an incorrect byte range')
    if browser_range_size is not None:
        exposed = {name.strip().lower() for value in headers.get('access-control-expose-headers', [])
                   for name in value.split(',')}
        if (headers.get('access-control-allow-origin') != ['*'] or exposed.isdisjoint({'*', 'content-range'})):
            raise ValueError('Media host did not return a browser-readable byte range')
    return status, body


def verify_seek_ranges(url, path):
    size = path.stat().st_size
    if size == 0:
        raise ValueError('Cannot verify ranges of an empty file')
    length = min(size, 4096)
    offsets = sorted({0, (size - length) // 2, size - length})
    with path.open('rb') as source:
        for start in offsets:
            _, body = fetch_https(url, limit=length, timeout=15, byte_range=(start, start + length - 1, size))
            source.seek(start)
            if body != source.read(length):
                raise ValueError(f'Range bytes differ from the downloaded media at offset {start}')
    return offsets
