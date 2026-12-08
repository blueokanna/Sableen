import 'dart:convert';
import 'dart:io';

import 'src/rust/api/library.dart';
import 'publisher_sources.dart';

const _mediaHost = 'zshipricf.farsunpteltd.net';
const _timeout = Duration(seconds: 15);

bool isPublisherEpisode(Episode episode) =>
    episode.url.startsWith('https://www.flickreels.net/');

bool _isMedia(Uri uri) =>
    uri.scheme == 'https' &&
    uri.authority == _mediaHost &&
    !uri.hasFragment &&
    uri.path.startsWith('/playlet-hls/');

Future<String> _readText(HttpClient client, Uri uri, int limit) async {
  final request = await client.getUrl(uri).timeout(_timeout);
  request.followRedirects = false;
  final response = await request.close().timeout(_timeout);
  if (response.statusCode != HttpStatus.ok) {
    await response.listen(null).cancel();
    throw HttpException('Publisher returned HTTP ${response.statusCode}');
  }
  final bytes = <int>[];
  await for (final chunk in response.timeout(_timeout)) {
    if (bytes.length + chunk.length > limit) {
      throw const FormatException('Publisher response too large');
    }
    bytes.addAll(chunk);
  }
  return utf8.decode(bytes);
}

Future<Uri> publisherPlaylist(HttpClient client, Episode episode) async {
  final sources = await PublisherSource.sources;
  final source = sources
      .where((s) => episode.url.startsWith(s.pageBase))
      .firstOrNull;
  if (source == null) throw const FormatException('Unknown publisher edition');
  final number = int.tryParse(episode.url.substring(source.pageBase.length));
  if (number == null ||
      number < 1 ||
      episode.url != '${source.pageBase}$number') {
    throw const FormatException('Invalid episode page');
  }
  final html = await _readText(client, Uri.parse(episode.url), 2 << 20);
  final scripts = RegExp(
    r'''<script\b[^>]*\s+type\s*=\s*["']application/ld\+json["'][^>]*>(.*?)</script\s*>''',
    dotAll: true,
    caseSensitive: false,
  );
  final expectedName = source.episodeName.replaceAll('{n}', '$number');
  final durationMs = episode.durationMs;
  if (durationMs == null || durationMs <= 0) {
    throw const FormatException('Missing publisher episode duration');
  }
  final streams = <Uri>{};
  for (final match in scripts.allMatches(html)) {
    Object? data;
    try {
      data = jsonDecode(match[1]!);
    } on FormatException {
      continue;
    }
    if (data case {
      '@type': 'VideoObject',
      'name': final String name,
      'contentUrl': final String url,
      'duration': final String duration,
    }) {
      final uri = Uri.tryParse(url);
      final clock = RegExp(r'^PT(?:(\d{1,4})M)?(?:(\d{1,2})S)?$')
          .firstMatch(duration);
      final seconds = clock == null
          ? 0
          : 60 * int.parse(clock[1] ?? '0') + int.parse(clock[2] ?? '0');
      if (name.trim().replaceAll(RegExp(r'\s+'), ' ') == expectedName &&
          seconds > 0 &&
          (durationMs - seconds * 1000).abs() <= 1000 &&
          uri != null &&
          _isMedia(uri) &&
          uri.path.endsWith('.m3u8')) {
        streams.add(uri);
      }
    }
  }
  if (streams.length != 1) {
    throw const FormatException('Expected one matching public episode stream');
  }
  return streams.single;
}

Future<List<Uri>> publisherSegments(
  HttpClient client,
  Uri playlist,
  int durationMs,
) async => parsePublisherSegments(
  await _readText(client, playlist, 256 << 10),
  playlist,
  durationMs,
);

List<Uri> parsePublisherSegments(String text, Uri playlist, int durationMs) {
  final lines = const LineSplitter().convert(text.trim());
  if (!_isMedia(playlist) ||
      !playlist.path.endsWith('.m3u8') ||
      lines.length < 4 ||
      lines.first != '#EXTM3U' ||
      lines.last != '#EXT-X-ENDLIST') {
    throw const FormatException('Unsupported publisher playlist');
  }
  final header = RegExp(
    r'^#EXT-X-(VERSION|TARGETDURATION|MEDIA-SEQUENCE):\d+$',
  );
  final length = RegExp(r'^#EXTINF:(\d+(?:\.\d+)?),[^\r\n]*$');
  final urls = <Uri>[];
  final paths = <String>{};
  var seconds = 0.0;
  double? pending;
  for (final line in lines.skip(1).take(lines.length - 2)) {
    if (line.isEmpty) continue;
    if (urls.isEmpty && pending == null && header.hasMatch(line)) continue;
    if (line.startsWith('#')) {
      final match = length.firstMatch(line);
      if (pending != null || match == null) {
        throw const FormatException('Unsupported publisher playlist tag');
      }
      pending = double.parse(match[1]!);
      if (!pending.isFinite || pending <= 0) {
        throw const FormatException('Invalid segment duration');
      }
      continue;
    }
    if (pending == null || RegExp(r'[\x00-\x20\x7f\\]').hasMatch(line)) {
      throw const FormatException('Missing segment duration or invalid URL');
    }
    final uri = playlist.resolve(line);
    if (!_isMedia(uri) ||
        !uri.path.endsWith('.ts') ||
        !paths.add(uri.path) ||
        urls.length >= 512) {
      throw const FormatException('Invalid media segment');
    }
    urls.add(uri);
    seconds += pending;
    pending = null;
  }
  if (pending != null ||
      urls.isEmpty ||
      (seconds * 1000 - durationMs).abs() > 1000) {
    throw const FormatException(
      'Publisher playlist duration differs from episode',
    );
  }
  return urls;
}
