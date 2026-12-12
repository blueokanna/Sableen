import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'src/rust/api/discovery.dart';

Future<String> loadPublicCharts() async {
  if (!kIsWeb) return fetchPublicCharts().timeout(const Duration(seconds: 30));
  return _publicJson('api/discovery', limit: 2 << 20);
}

Future<String> loadPublicSearch(String query, int page) async {
  if (!kIsWeb) {
    return fetchPublicSearch(
      query: query,
      page: page,
    ).timeout(const Duration(seconds: 12));
  }
  return _publicJson(
    'api/search',
    limit: 2 << 20,
    query: {'query': query, 'page': '$page'},
  );
}

Future<List<PublicCastMember>> loadPublicCast(String id) async {
  final payload = kIsWeb
      ? await _publicJson('api/series/$id/cast', limit: 32 << 10)
      : await fetchPublicCast(id: id).timeout(const Duration(seconds: 12));
  return decodePublicCast(json: payload);
}

Future<String> _publicJson(
  String path, {
  required int limit,
  Map<String, String>? query,
}) async {
  var endpoint = Uri.base.resolve(path);
  if (query != null) endpoint = endpoint.replace(queryParameters: query);
  final client = http.Client();
  try {
    return await (() async {
      final request = http.Request('GET', endpoint)..followRedirects = false;
      final response = await client.send(request);
      if (response.statusCode != 200 ||
          response.headers['content-type']
                  ?.split(';')
                  .first
                  .trim()
                  .toLowerCase() !=
              'application/json') {
        await response.stream.listen(null).cancel();
        throw const FormatException('Online catalog is unavailable');
      }
      if ((response.contentLength ?? 0) > limit) {
        await response.stream.listen(null).cancel();
        throw const FormatException('Online catalog is too large');
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response.stream) {
        if (bytes.length + chunk.length > limit) {
          throw const FormatException('Online catalog is too large');
        }
        bytes.add(chunk);
      }
      return utf8.decode(bytes.takeBytes());
    })().timeout(const Duration(seconds: 12));
  } finally {
    client.close();
  }
}

Map<String, dynamic> chartRecord(PublicTitle title) => {
  'id': title.id,
  'title': title.title,
  'tags': title.tags,
  'cover': title.cover,
  'description': title.description,
  'episode_count': title.episodeCount,
  'guest_keys': title.guestKeys,
  'comic': title.comic,
};
