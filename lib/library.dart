import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';

import 'discovery.dart';
import 'src/rust/api/discovery.dart';
import 'src/rust/api/library.dart';
import 'src/rust/api/theater.dart';
import 'episode_media.dart';
import 'publisher_sources.dart';
import 'search.dart';
import 'series_cache.dart';

enum Publisher { hongguo, comic }

class Library extends ChangeNotifier {
  Library(this.disk);

  final SharedPreferencesAsync disk;
  static const _historyKey = 'history.v1.builtin.public.v1';
  static const _favoritesKey = 'favorites.v1';
  final _favorites = ValueNotifier<Set<String>>(const {});
  ValueListenable<Set<String>> get favorites => _favorites;
  static const _searchesKey = 'searches.v1';
  final _searches = ValueNotifier<List<String>>(const []);
  ValueListenable<List<String>> get recentSearches => _searches;
  Future<void> _searchWrites = Future.value();
  Future<void> _favoriteWrites = Future.value();
  bool _favoritesUnreadable = false;
  final _random = Random();
  static const _discoveryKey = 'discovery.public.v1';
  final _online = <String, PublicTitle>{};
  Map<String, String> _descriptions = const {};
  final _cast = <String, List<PublicCastMember>>{};
  List<String> _popular = const [];
  int? chartsUpdated;
  Future<bool>? _refreshingCharts;
  final _catalogChanges = ValueNotifier(0);
  Listenable get catalogChanges => _catalogChanges;
  bool isOnlineTitle(String id) =>
      _online.containsKey(id) && !posters.containsKey(id);
  String? descriptionFor(Drama drama) =>
      _descriptions[catalogId(drama.id)] ?? _online[drama.id]?.description;
  Future<List<PublicCastMember>> castFor(Drama drama) async {
    final id = catalogId(drama.id);
    if (!RegExp(r'^\d{1,30}$').hasMatch(id)) return const [];
    if (_cast[id] case final saved?) return saved;
    final credits = await loadPublicCast(id);
    if (_cast.length >= 32 && !_cast.containsKey(id)) {
      _cast.remove(_cast.keys.first);
    }
    return _cast[id] = credits;
  }

  List<Drama> get catalog => [
    ...dramas,
    for (final id in _popular)
      if (isOnlineTitle(id)) ?byId[id],
    for (final id in favorites.value)
      if (!posters.containsKey(id) && !_popular.contains(id)) ?byId[id],
  ];
  List<Drama> dramas = const [];
  List<Drama> downloadCatalog = const [];
  List<Progress> history = const [];
  Map<String, Drama> byId = const {};
  Map<String, Publisher> publishers = const {};
  Map<String, String> posters = const {};
  Map<String, String> _catalogIds = const {};
  Map<String, List<Drama>> _editions = const {};
  final _hydratedSeries = <String>{};
  final _hydrated = <String, Drama>{};
  final _hydratedAt = <String, int>{};
  Future<void> _seriesWrites = Future.value();
  bool _seriesWriteQueued = false;
  final _searchCache = <String, ({int at, List<String> ids})>{};
  String catalogId(String id) => _catalogIds[id] ?? id;
  static final _hongguoSeriesId = RegExp(r'^\d{4,30}$');

  bool canLoadEpisodes(Drama drama) =>
      !kIsWeb &&
      publishers.containsKey(drama.id) &&
      catalogId(drama.id) == drama.id &&
      _hongguoSeriesId.hasMatch(drama.id);

  /// Cached app episode lists are refreshed after half a day. A missing or
  /// future timestamp is treated as stale so clock changes cannot pin an old
  /// list forever.
  bool shouldRefreshSeries(String id) {
    if (!_hydratedSeries.contains(id)) return true;
    final savedAt = _hydratedAt[id];
    if (savedAt == null) return true;
    final age = DateTime.now().millisecondsSinceEpoch ~/ 1000 - savedAt;
    return age < 0 || age >= const Duration(hours: 12).inSeconds;
  }

  List<Drama> editionsFor(Drama drama) =>
      _editions[catalogId(drama.id)]
          ?.map((edition) => byId[edition.id] ?? edition)
          .toList(growable: false) ??
      [drama];
  Drama guestEdition(Drama drama) {
    if (drama.fullEpisodes.isNotEmpty ||
        drama.episodes.any((e) => e.playsHongguoApp)) {
      return drama;
    }
    return editionsFor(drama)
            .where((d) => d.fullEpisodes.isNotEmpty)
            .firstOrNull ??
        drama;
  }

  List<Drama> localSearch(String keyword) =>
      rankSearchResults(keyword, byId.values, descriptionOf: descriptionFor);

  /// Uses the public keyword index when the query is long enough to benefit
  /// from it. Results are folded into the same catalog entries as the charts,
  /// so a searched title opens with the normal episode lookup.
  Future<List<Drama>> searchOnline(String keyword) async {
    final query = keyword.trim();
    if (query.runes.length < 2) return localSearch(query);
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final cached = _searchCache[query];
    if (cached != null && now - cached.at < 60) {
      final items = [for (final id in cached.ids) ?byId[id]];
      if (items.isNotEmpty) return items;
    }
    final payload = await loadPublicSearch(query, 1);
    final result = await decodePublicSearch(json: payload);
    final titles = [...result.titles];
    if (result.pages > 1) {
      final last = min(result.pages, 5);
      final extra = await Future.wait([
        for (var page = 2; page <= last; page++)
          () async {
            try {
              final json = await loadPublicSearch(query, page);
              return (await decodePublicSearch(json: json)).titles;
            } catch (_) {
              return const <PublicTitle>[];
            }
          }(),
      ]);
      for (final page in extra) {
        titles.addAll(page);
      }
    }
    _addOnlineTitles(titles);
    _catalogChanges.value++;
    final ranked = rankSearchResults(
      query,
      byId.values,
      descriptionOf: descriptionFor,
    );
    _searchCache[query] = (
      at: now,
      ids: [for (final drama in ranked) drama.id],
    );
    while (_searchCache.length > 20) {
      _searchCache.remove(_searchCache.keys.first);
    }
    return ranked;
  }

  /// Replaces one title after its complete app episode list has been fetched.
  /// The catalog order and the online/favorite maps remain untouched. The
  /// episode list is cached so playback still works after a cold start.
  void adopt(Drama drama) {
    _hydratedSeries.add(drama.id);
    _hydrated[drama.id] = drama;
    _hydratedAt[drama.id] = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    byId = {...byId, drama.id: drama};
    dramas = [for (final item in dramas) item.id == drama.id ? drama : item];
    downloadCatalog = [
      for (final item in downloadCatalog) item.id == drama.id ? drama : item,
    ];
    unawaited(_persistHydrated());
    _catalogChanges.value++;
    notifyListeners();
  }

  bool historyDamaged = false;
  bool writeFailed = false;
  Future<void> _writes = Future.value();
  bool _historyWriteQueued = false;
  Future<void> get pendingWrites => _writes;

  Future<void> restore() async {
    await _seriesWrites;
    _online.clear();
    _descriptions = const {};
    _popular = const [];
    _hydratedSeries.clear();
    _hydrated.clear();
    _hydratedAt.clear();
    chartsUpdated = null;
    final titles = <String, Drama>{};
    final origins = <String, Publisher>{};
    final covers = <String, String>{};
    final catalogs = <List<Drama>>[];
    final previousCuts = <Drama>[];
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
          supportsCenc: !kIsWeb,
          hongguoSeries: !kIsWeb,
          supplemental: bySeries[record.id]?.episodes ?? const [],
        );
        if (record.episodes.any(
          (e) =>
              e.isPreview && drama.fullEpisodes.any((full) => full.id == e.id),
        )) {
          previousCuts.add(
            record.forPlayback(renditions, supportsCenc: !kIsWeb),
          );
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
    await _restoreSearches();
    await _restoreCharts();
    await _restoreSeriesCache();
    await _writes;
    try {
      final encoded = await disk.getString(_historyKey);
      if (encoded != null && encoded.length > 2 << 20) {
        throw const FormatException();
      }
      final stored = encoded == null
          ? const <Progress>[]
          : await unpackHistory(bytes: base64Decode(encoded));
      // Use the merged catalog: an online or hydrated title is not part of the
      // bundle-only `titles` map, but its progress is still valid.
      history = stored
          .where(
            (p) => byId[p.drama]?.publishedIds?.contains(p.episode) == true,
          )
          .toList();
      historyDamaged = false;
    } catch (_) {
      historyDamaged = true;
    }
  }

  Future<void> _restoreSearches() async {
    try {
      final stored = await disk.getStringList(_searchesKey);
      if (stored == null) return;
      _searches.value = List.unmodifiable(
        await updateSearchHistory(
          history: stored,
          action: SearchHistoryAction.add,
          keyword: '',
        ),
      );
    } catch (_) {
      // Leave the search field usable if local storage is unavailable.
    }
  }

  Future<void> changeSearches(
    SearchHistoryAction action, [
    String keyword = '',
  ]) {
    final operation = _searchWrites.then((_) async {
      final next = await updateSearchHistory(
        history: _searches.value,
        action: action,
        keyword: keyword,
      );
      if (listEquals(next, _searches.value)) return;
      await disk.setStringList(_searchesKey, next);
      _searches.value = List.unmodifiable(next);
    });
    _searchWrites = operation.then<void>((_) {}, onError: (Object _) {});
    return operation;
  }

  Future<void> _restoreCharts() async {
    try {
      final cached = await disk.getString(_discoveryKey);
      if (cached != null) {
        final charts = await decodePublicCharts(json: cached);
        _applyCharts(charts);
      }
    } catch (_) {
      // A fresh request can replace an unreadable discovery cache.
    }
    final saved = await Future.wait(
      favorites.value.map((id) async {
        if (byId.containsKey(id)) return null;
        try {
          final record = await disk.getString('$_discoveryKey.favorite.$id');
          if (record == null) return null;
          final charts = await decodePublicCharts(json: record);
          return charts.titles.where((title) => title.id == id).singleOrNull;
        } catch (_) {
          return null;
        }
      }),
    );
    final titles = saved.nonNulls.toList();
    if (titles.isNotEmpty) _addOnlineTitles(titles);
  }

  Future<bool> refreshCharts() => _refreshingCharts ??= _fetchCharts()
      .whenComplete(() => _refreshingCharts = null);

  Future<bool> _fetchCharts() async {
    try {
      final payload = await loadPublicCharts();
      final charts = await decodePublicCharts(json: payload);
      _applyCharts(charts);
      await disk.setString(_discoveryKey, payload).catchError((Object _) {});
      return true;
    } catch (_) {
      return false;
    }
  }

  void _applyCharts(PublicCharts charts) {
    _searchCache.clear();
    chartsUpdated = charts.updated;
    _descriptions = {
      for (final title in charts.titles) title.id: ?title.description,
    };
    _popular = charts.titles.map((title) => title.id).toList();
    final retained = {..._popular, ...favorites.value};
    for (final id
        in _online.keys.where((id) => !retained.contains(id)).toList()) {
      if (_hydratedSeries.contains(id)) continue;
      _online.remove(id);
      byId.remove(id);
      publishers.remove(id);
    }
    _addOnlineTitles(charts.titles);
    _catalogChanges.value++;
  }

  void _addOnlineTitles(List<PublicTitle> titles) {
    final current = {...byId};
    final origins = {...publishers};
    for (final title in titles) {
      if (posters.containsKey(title.id)) continue;
      _online[title.id] = title;
      origins[title.id] = title.comic ? Publisher.comic : Publisher.hongguo;
      // Keep published episode IDs from previously opened titles.
      if (current.containsKey(title.id)) continue;
      current[title.id] = Drama(
        id: title.id,
        title: title.title,
        tags: title.tags,
        cover: title.cover,
        episodeCount: title.episodeCount,
        publishedIds: const [],
        episodes: const [],
      );
    }
    byId = current;
    publishers = origins;
  }

  Future<void> _restoreSeriesCache() async {
    try {
      final encoded = await disk.getString(seriesCacheKey);
      if (encoded == null) return;
      final cached = decodeSeriesCache(encoded);
      if (cached.isEmpty) return;
      final current = {...byId};
      final origins = {...publishers};
      for (final entry in cached) {
        final saved = entry.drama;
        final listed = current[saved.id];
        // Older installs cached only metadata. Keep the current catalog's
        // preview sources in that case and overlay the cached episode list
        // when the anonymous app supplied one.
        final existingMedia = {
          for (final episode in listed?.episodes ?? const <Episode>[])
            if (episode.isFullLength ||
                episode.isPreview ||
                episode.playsHongguoApp)
              episode.id: episode,
        };
        final episodes = saved.episodes.isEmpty
            ? listed?.episodes ?? const <Episode>[]
            : [
                for (final episode in saved.episodes)
                  existingMedia[episode.id] ?? episode,
              ];
        final order = <String>{
          ...?listed?.publishedIds,
          ...?saved.publishedIds,
        };
        final drama = Drama(
          id: saved.id,
          title: listed?.title ?? saved.title,
          tags: listed != null && listed.tags.isNotEmpty
              ? listed.tags
              : saved.tags,
          cover: listed?.cover ?? saved.cover,
          seriesGroup: listed?.seriesGroup ?? saved.seriesGroup,
          seasonNumber: listed?.seasonNumber ?? saved.seasonNumber,
          episodeCount: [
            if (saved.episodeCount != null) saved.episodeCount!,
            if (listed?.episodeCount != null) listed!.episodeCount!,
            order.length,
          ].reduce(max),
          publishedIds: order.isEmpty ? null : order.toList(),
          episodes: episodes,
        );
        _hydratedSeries.add(drama.id);
        _hydrated[drama.id] = drama;
        _hydratedAt[drama.id] = entry.savedAt;
        current[drama.id] = drama;
        origins.putIfAbsent(drama.id, () => Publisher.hongguo);
        dramas = [
          for (final item in dramas) item.id == drama.id ? drama : item,
        ];
        downloadCatalog = [
          for (final item in downloadCatalog)
            item.id == drama.id ? drama : item,
        ];
      }
      byId = current;
      publishers = origins;
      notifyListeners();
    } catch (_) {
      // The current catalog still resolves titles when legacy data is damaged.
    }
  }

  Future<void> _persistHydrated() {
    if (_seriesWriteQueued) return _seriesWrites;
    _seriesWriteQueued = true;
    _seriesWrites = _seriesWrites.then((_) async {
      _seriesWriteQueued = false;
      try {
        final snapshot = [
          for (final entry in _hydrated.entries)
            CachedSeries(
              drama: entry.value,
              savedAt: _hydratedAt[entry.key] ?? 0,
            ),
        ];
        await disk.setString(seriesCacheKey, encodeSeriesCache(snapshot));
      } catch (_) {
        // In-memory playback remains available if persistence fails.
      }
    });
    return _seriesWrites;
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
      final removed = next.remove(id);
      if (!removed) {
        next.add(id);
        if (_online[id] case final title?) {
          await disk.setString(
            '$_discoveryKey.favorite.$id',
            jsonEncode({
              'updated': chartsUpdated ?? 1,
              'titles': [chartRecord(title)],
            }),
          );
        }
      }
      await disk.setString(_favoritesKey, jsonEncode(next.toList()));
      _favorites.value = Set.unmodifiable(next);
      if (removed && _online.containsKey(id)) {
        await disk
            .remove('$_discoveryKey.favorite.$id')
            .catchError((Object _) {});
      }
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
            drama.episodes.any(
              (e) => e.id == p.episode && (e.isFullLength || e.playsHongguoApp),
            ),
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
    final candidates = catalog;
    final visible = {for (final d in candidates) d.id};
    // A watched title can leave the public chart while its cached metadata
    // still contributes to genre affinity. Keep those inputs out of the feed.
    final watchedIds = {for (final p in history) catalogId(p.drama)}
      ..removeAll(visible);
    final ids = await discoverTitles(
      candidates: [
        for (final d in candidates) Candidate(id: d.id, tags: d.tags),
        for (final id in watchedIds)
          if (byId[id] case final drama?) Candidate(id: id, tags: drama.tags),
      ],
      popular: _popular,
      seed: _random.nextInt(0x7fffffff),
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
    return [
      for (final id in ids)
        if (visible.contains(id)) ?byId[id],
    ];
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
    if (_historyWriteQueued) return _writes;
    _historyWriteQueued = true;
    _writes = _writes.then((_) async {
      _historyWriteQueued = false;
      try {
        final data = await packHistory(entries: history);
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
