import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'src/rust/api/library.dart';
import 'src/rust/api/theater.dart';
import 'publisher_sources.dart';

bool isPublisherEpisode(Episode episode) =>
    episode.url.startsWith('https://www.flickreels.net/');

// Use Android's trusted certificates for the publisher's HTTPS connection.
Future<String> _androidText(
  Uri uri,
  String proxy,
  String accept,
  int limit,
) async {
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 8)
    ..findProxy = (_) => proxy;
  Future<String> read() async {
    for (var attempt = 0; ; attempt++) {
      final request = await client.getUrl(uri);
      request.followRedirects = false;
      request.headers.set(HttpHeaders.acceptHeader, accept);
      request.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        await response.listen(null).cancel();
        if (attempt == 0 &&
            const {404, 502, 503, 504}.contains(response.statusCode) &&
            response.headers[HttpHeaders.retryAfterHeader] == null) {
          await Future<void>.delayed(const Duration(seconds: 1));
          continue;
        }
        if (response.statusCode < 500 ||
            response.headers[HttpHeaders.retryAfterHeader] != null) {
          throw const FormatException('Publisher refused the request');
        }
        throw HttpException('HTTP ${response.statusCode}');
      }
      if (response.contentLength > limit) {
        await response.listen(null).cancel();
        throw const FormatException('Publisher response exceeds size limit');
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response) {
        if (bytes.length + chunk.length > limit) {
          throw const FormatException('Publisher response exceeds size limit');
        }
        bytes.add(chunk);
      }
      return utf8.decode(bytes.takeBytes());
    }
  }

  try {
    return await read().timeout(const Duration(seconds: 25));
  } finally {
    client.close(force: true);
  }
}

Future<Uri> publisherPlaylist(String proxy, Episode episode) async {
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
  final expectedName = source.episodeName.replaceAll('{n}', '$number');
  final durationMs = episode.durationMs;
  if (durationMs == null || durationMs <= 0) {
    throw const FormatException('Missing publisher episode duration');
  }
  try {
    if (Platform.isAndroid) {
      final html = await _androidText(
        Uri.parse(episode.url),
        proxy,
        'text/html',
        2 << 20,
      );
      return Uri.parse(
        await parsePublisherPlaylist(
          html: html,
          expectedName: expectedName,
          durationMs: durationMs,
        ),
      );
    }
    return Uri.parse(
      await fetchPublisherPlaylist(
        page: episode.url,
        expectedName: expectedName,
        durationMs: durationMs,
        proxyRoute: proxy,
      ),
    );
  } on TimeoutException {
    rethrow;
  } on IOException {
    rethrow;
  } catch (_) {
    throw const FormatException('Expected one matching public episode stream');
  }
}

Future<List<Uri>> publisherSegments(
  String proxy,
  Uri playlist,
  int durationMs,
) async {
  try {
    if (playlist.scheme != 'https' ||
        playlist.host != 'zshipricf.farsunpteltd.net' ||
        playlist.userInfo.isNotEmpty ||
        playlist.hasPort ||
        playlist.hasFragment ||
        !playlist.path.startsWith('/playlet-hls/') ||
        !playlist.path.endsWith('.m3u8')) {
      throw const FormatException('Invalid publisher playlist URL');
    }
    final segments = Platform.isAndroid
        ? await parsePublisherSegments(
            text: await _androidText(playlist, proxy, '*/*', 256 << 10),
            playlist: playlist.toString(),
            durationMs: durationMs,
          )
        : await fetchPublisherSegments(
            playlist: playlist.toString(),
            durationMs: durationMs,
            proxyRoute: proxy,
          );
    return segments.map(Uri.parse).toList(growable: false);
  } on TimeoutException {
    rethrow;
  } on IOException {
    rethrow;
  } catch (_) {
    throw const FormatException('Invalid public episode playlist');
  }
}
