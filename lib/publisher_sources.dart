import 'dart:convert';

import 'package:flutter/services.dart';

class PublisherSource {
  const PublisherSource(
    this.catalogId,
    this.editionId,
    this.pageBase,
    this.episodeName,
  );

  final String catalogId;
  final String editionId;
  final String pageBase;
  final String episodeName;

  static final Future<List<PublisherSource>> sources = _load();

  static Future<List<PublisherSource>> _load() async {
    final entries = jsonDecode(
      await rootBundle.loadString('assets/publishers/flickreels-sources.json'),
    ) as List;
    return [
      for (final entry in entries)
        PublisherSource(
          entry['catalogId'],
          entry['editionId'],
          Uri.parse(entry['pageBase']).toString(),
          entry['episodeName'],
        ),
    ];
  }
}
