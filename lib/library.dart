import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';

import 'src/rust/api/library.dart';
import 'episode_media.dart';
import 'hongguo_guest.dart';
import 'publisher_sources.dart';

enum Publisher { hongguo, comic }

class Library extends ChangeNotifier {
  Library(this.disk);

  final SharedPreferencesAsync disk;
  static const _historyKey = 'history.v1.builtin.public.v1';
  static const _favoritesKey = 'favorites.v1';
  final _favorites = ValueNotifier<Set<String>>(const {});
  ValueListenable<Set<String>> get favorites => _favorites;
  Future<void> _favoriteWrites = Future.value();
  bool _favoritesUnreadable = false;
  final _random = Random();
  List<Drama> dramas = const [];
  List<Drama> downloadCatalog = const [];
  List<Progress> history = const [];
  Map<String, Drama> byId = const {};
  Map<String, Publisher> publishers = const {};
  Map<String, String> posters = const {};
  HongguoGuestPages guestPages = const HongguoGuestPages.empty();
  Map<String, String> _catalogIds = const {};
  Map<String, List<Drama>> _editions = const {};
  String catalogId(String id) => _catalogIds[id] ?? id;
  List<Drama> editionsFor(Drama drama) =>
      _editions[catalogId(drama.id)] ?? [drama];
  Drama guestEdition(Drama drama) {
    if (drama.fullEpisodes.isNotEmpty) return drama;
    return editionsFor(drama)
            .where((d) => d.fullEpisodes.isNotEmpty)
            .firstOrNull ??
        drama;
  }

  bool historyDamaged = false;
  bool writeFailed = false;
  Future<void> _writes = Future.value();
  Future<void> get pendingWrites => _writes;

  Future<void> restore() async {
    final titles = <String, Drama>{};
    final origins = <String, Publisher>{};
    final covers = <String, String>{};
    final catalogs = <List<Drama>>[];
    final previousCuts = <Drama>[];
    guestPages = await HongguoGuestPages.load();
    final supplemental = kIsWeb
        ? const <Drama>[]
        : await parseCatalog(
            bytes: Uint8List.sublistView(
              await rootBundle.load('assets/publishers/flickreels.json'),
            ),
          );
    final bySeries = {for (final series in supplemental) series.id: series};
    final renditions = jsonDecode(
      await rootBundle.loadString('assets/renditions/index.json'),
    ) as Map<String, dynamic>;
    for (final category in Publisher.values) {
      final data = await rootBundle.load(
        'assets/catalogs/${category.name}.json',
      );
      final source = await parseCatalog(bytes: Uint8List.sublistView(data));
      if (source.isEmpty) throw const FormatException('Empty Hongguo category');
      final items = <Drama>[];
      for (final record in source) {
        final drama = record.forPlayback(
          renditions,
          supplemental: bySeries[record.id]?.episodes ?? const [],
        );
        if (record.episodes.any(
          (e) =>
              e.isPreview && drama.fullEpisodes.any((full) => full.id == e.id),
        )) {
          previousCuts.add(record.forPlayback(renditions));
        }
        if (titles.containsKey(drama.id)) {
          throw const FormatException('Duplicate title ID');
        }
        items.add(drama);
        covers[drama.id] =
            'assets/posters/${category.name}-${drama.publishedIds!.first}.webp';
        titles[drama.id] = drama;
        origins[drama.id] = category;
      }
      catalogs.add(items);
    }
    final catalogIds = <String, String>{};
    final editions = <String, List<Drama>>{};
    if (!kIsWeb) {
      for (final source in await PublisherSource.sources) {
        if (source.editionId == source.catalogId) continue;
        final original = titles[source.catalogId];
        final edition = bySeries[source.editionId]?.forPlayback(renditions);
        if (original == null ||
            edition == null ||
            titles.containsKey(edition.id)) {
          throw const FormatException('Invalid publisher edition');
        }
        titles[edition.id] = edition;
        origins[edition.id] = origins[original.id]!;
        covers[edition.id] = covers[original.id]!;
        catalogIds[edition.id] = original.id;
        (editions[original.id] ??= [original]).add(edition);
      }
    }
    _catalogIds = catalogIds;
    _editions = editions;
    byId = titles;
    dramas = [
      for (var rank = 0; catalogs.any((items) => rank < items.length); rank++)
        for (final items in catalogs)
          if (rank < items.length) items[rank],
    ];
    publishers = origins;
    downloadCatalog = [...previousCuts, ...titles.values];
    posters = covers;
    await restoreFavorites();
    await _writes;
    try {
      final encoded = await disk.getString(_historyKey);
      if (encoded != null && encoded.length > 2 << 20) {
        throw const FormatException();
      }
      final stored = encoded == null
          ? const <Progress>[]
          : await unpackHistory(bytes: base64Decode(encoded));
      history = stored
          .where(
            (p) => titles[p.drama]?.publishedIds?.contains(p.episode) == true,
          )
          .toList();
      historyDamaged = false;
    } catch (_) {
      historyDamaged = true;
    }
  }

  Future<void> _readFavorites() async {
    final saved = await disk.getString(_favoritesKey);
    final ids = saved == null ? const [] : jsonDecode(saved);
    if (ids is! List || ids.any((id) => id is! String || id.isEmpty)) {
      throw const FormatException('Invalid favorites');
    }
    _favorites.value = Set.unmodifiable(ids.cast<String>());
    _favoritesUnreadable = false;
  }

  Future<void> restoreFavorites() async {
    await _favoriteWrites;
    try {
      await _readFavorites();
    } catch (_) {
      _favoritesUnreadable = true;
    }
  }

  Future<void> toggleFavorite(String id) {
    final write = _favoriteWrites.then((_) async {
      if (_favoritesUnreadable) await _readFavorites();
      final next = Set<String>.of(_favorites.value);
      if (!next.remove(id)) next.add(id);
      await disk.setString(_favoritesKey, jsonEncode(next.toList()));
      _favorites.value = Set.unmodifiable(next);
    });
    _favoriteWrites = write.then<void>((_) {}, onError: (Object _) {});
    return write;
  }

  Progress? latest(String id, [String? episode]) => history
      .where((p) => p.drama == id && (episode == null || episode == p.episode))
      .firstOrNull;

  Progress? latestPlayable(Drama drama) => history
      .where(
        (p) =>
            p.drama == drama.id &&
            drama.fullEpisodes.any((e) => e.id == p.episode),
      )
      .firstOrNull;

  List<Drama> seasonsFor(Drama drama) {
    final group = drama.seriesGroup;
    if (group == null) return [drama];
    final publisher = publishers[drama.id];
    return dramas
        .where(
          (season) =>
              season.seriesGroup == group && publishers[season.id] == publisher,
        )
        .map(
          (season) =>
              season.id == catalogId(drama.id) ? drama : guestEdition(season),
        )
        .toList()
      ..sort((a, b) => a.seasonNumber!.compareTo(b.seasonNumber!));
  }

  Drama? neighboringSeason(Drama drama, int offset) {
    final seasons = seasonsFor(drama);
    final index = seasons.indexWhere((season) => season.id == drama.id);
    final target = index + offset;
    return index >= 0 && target >= 0 && target < seasons.length
        ? seasons[target]
        : null;
  }

  Future<List<Drama>> ranked() async {
    if (!history.any((entry) => entry.watchedMs > 0)) {
      return List<Drama>.of(dramas)..shuffle(_random);
    }
    final ids = await recommendations(
      candidates: [for (final d in dramas) Candidate(id: d.id, tags: d.tags)],
      entries: [
        for (final p in history)
          if (_catalogIds[p.drama] case final id?)
            Progress(
              drama: id,
              episode: p.episode,
              positionMs: p.positionMs,
              durationMs: p.durationMs,
              watchedMs: p.watchedMs,
              updated: p.updated,
              completed: p.completed,
            )
          else
            p,
      ],
      now: DateTime.now().millisecondsSinceEpoch ~/ 1000,
    );
    return [for (final id in ids) ?byId[id]];
  }

  Future<Drama?> nextDrama(Set<String> playedInSession) async {
    final rankedTitles = await ranked();
    return rankedTitles
        .map(guestEdition)
        .where(
          (drama) =>
              drama.fullEpisodes.isNotEmpty &&
              !playedInSession.contains(drama.id),
        )
        .firstOrNull;
  }

  Future<void> _persist() {
    final snapshot = history;
    _writes = _writes.then((_) async {
      try {
        final data = await packHistory(entries: snapshot);
        await disk.setString(_historyKey, base64Encode(data));
        if (writeFailed) {
          writeFailed = false;
          notifyListeners();
        }
      } catch (_) {
        writeFailed = true;
        notifyListeners();
      }
    });
    return _writes;
  }

  void record(Progress entry) {
    if (historyDamaged) return;
    history = [
      entry,
      ...history
          .where((p) => p.drama != entry.drama || p.episode != entry.episode)
          .take(511),
    ];
    scheduleMicrotask(notifyListeners);
    unawaited(_persist());
  }

  Future<void> clearHistory() async {
    history = [];
    historyDamaged = false;
    notifyListeners();
    await _persist();
  }
}
