import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'design.dart';

class HongguoGuestPages {
  const HongguoGuestPages.empty() : _pages = const {};

  const HongguoGuestPages._(this._pages);

  final Map<String, Map<String, Uri>> _pages;

  Uri? episode(String seriesId, String episodeId) =>
      _pages[seriesId]?[episodeId];

  bool hasEpisodes(String seriesId) => _pages[seriesId]?.isNotEmpty ?? false;

  HongguoGuestPages withSeries(Map<String, Map<String, Uri>> series) =>
      HongguoGuestPages._({
        ..._pages,
        for (final entry in series.entries)
          entry.key: {...entry.value, ...?_pages[entry.key]},
      });

  static Future<HongguoGuestPages> load() async => HongguoGuestPages.parse(
    await rootBundle.loadString('assets/publishers/hongguo-guests.json'),
  );

  factory HongguoGuestPages.parse(String json) {
    if (jsonDecode(json) case {'version': 1, 'series': final Map series}) {
      final pages = <String, Map<String, Uri>>{};
      for (final entry in series.entries) {
        final id = entry.key as String;
        if (!RegExp(r'^\d{1,30}$').hasMatch(id) || entry.value is! Map) {
          throw const FormatException('Invalid Hongguo guest series');
        }
        final playerPage = RegExp(
          '^https://hongguoduanju\\.com/player/$id(?:/(?:[0-9]{1,30}|v1_[A-Za-z0-9_-]{8,128}))?\$',
        );
        final episodes = <String, Uri>{};
        for (final item in (entry.value as Map).entries) {
          final url = item.value;
          if (url is! String || !playerPage.hasMatch(url)) {
            throw const FormatException('Invalid Hongguo guest player page');
          }
          episodes[item.key as String] = Uri.parse(url);
        }
        pages[id] = episodes;
      }
      return HongguoGuestPages._(pages);
    }
    throw const FormatException('Invalid Hongguo guest pages');
  }
}

Future<void> openHongguoGuestPage(BuildContext context, Uri page) async {
  try {
    if (await launchUrl(page, mode: LaunchMode.externalApplication)) return;
  } on PlatformException {
    // The URL remains available to copy when no browser can be opened.
  }
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(context.zh('无法打开红果官网', '無法開啟紅果官網')),
      action: SnackBarAction(
        label: context.zh('复制链接', '複製連結'),
        onPressed: () =>
            Clipboard.setData(ClipboardData(text: page.toString())),
      ),
    ),
  );
}
