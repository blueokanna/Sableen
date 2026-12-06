import ipaddress
import re
import subprocess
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


def fetch_https(url, *, limit, timeout, output=None):
    if not public_url(url):
        raise ValueError('Expected a public HTTPS source URL')
    command = ['curl', '--disable', '--silent', '--show-error', '--proto', '=https',
               '--connect-timeout', str(min(timeout, 10)), '--max-time', str(timeout),
               '--retry', '1', '--retry-max-time', str(timeout), '--max-filesize', str(limit),
               '--write-out', '\n%{http_code}']
    if output is not None:
        command.extend(['--output', str(output)])
    try:
        result = subprocess.run([*command, '--', url], capture_output=True, check=True,
                                timeout=timeout * 2 + 5)
    except subprocess.CalledProcessError as error:
        raise ValueError(f'Source request failed (curl exit {error.returncode})') from None
    except subprocess.TimeoutExpired:
        raise ValueError('Source request timed out') from None
    body, separator, code = result.stdout.rpartition(b'\n')
    if not separator or not re.fullmatch(rb'[1-5]\d\d', code):
        raise ValueError('Source response has no valid HTTP status')
    status = int(code)
    if status == 200:
        size = output.stat().st_size if output is not None else len(body)
        if size > limit:
            raise ValueError('Source response exceeded its size limit')
    return status, body
