import 'dart:async';
import 'dart:math' show Random;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart' as rendering show ScrollCacheExtent;
import 'package:material_ui/material_ui.dart';

import 'design.dart';
import 'drama_shelf.dart';
import 'episode_media.dart';
import 'episode_picker.dart';
import 'hongguo_series.dart';
import 'library.dart';
import 'offline.dart';
import 'playback.dart';
import 'playback_window.dart';
import 'player_sheet.dart';
import 'preferences.dart';
import 'src/rust/api/library.dart';
import 'src/rust/api/theater.dart';
import 'theater_navigation.dart';

enum _Filter { all, recommended, live, comic }

class Home extends StatefulWidget {
  const Home({super.key, required this.library, required this.preferences});
  final Library library;
  final Preferences preferences;
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with WidgetsBindingObserver {
  int tab = 0;
  _Filter filter = _Filter.recommended;
  bool onlyFavorites = false;
  final _random = Random();
  List<String> _allOrder = const [];
  final search = TextEditingController();
  String query = '';
  List<Drama>? searchResults;
  bool searchLoading = false;
  bool searchFailed = false;
  int _searchGeneration = 0;
  Timer? searchTimer;
  Future<List<Drama>>? ranked;
  bool enteringTheater = false;
  String? loadingSeries;
  bool refreshing = false;
  bool refreshFailed = false;
  Timer? chartTimer;
  DateTime? lastRefresh;
  Library get library => widget.library;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ranked = library.ranked();
    unawaited(_refreshCharts());
    chartTimer = Timer.periodic(const Duration(minutes: 5), (_) {
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        unawaited(_refreshCharts());
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        DateTime.now().difference(lastRefresh ?? DateTime(2000)).inMinutes >=
            5) {
      unawaited(_refreshCharts());
    }
  }

  @override
  void dispose() {
    chartTimer?.cancel();
    searchTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    search.dispose();
    super.dispose();
  }

  void _shuffleAll() {
    final ids = library.catalog.map((title) => title.id).toList()
      ..shuffle(_random);
    if (ids.length > 1 && ids.first == _allOrder.firstOrNull) {
      final other = 1 + _random.nextInt(ids.length - 1);
      final first = ids.first;
      ids[0] = ids[other];
      ids[other] = first;
    }
    _allOrder = ids;
  }

  void _setFilter(_Filter value) => setState(() {
    filter = value;
    if (value == _Filter.all) _shuffleAll();
    if (value == _Filter.recommended) ranked = library.ranked();
  });

  Future<void> _changeSearches(
    SearchHistoryAction action, [
    String text = '',
  ]) async {
    try {
      await library.changeSearches(action, text);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.zh('搜索记录未能保存', '搜尋紀錄未能儲存'))),
      );
    }
  }

  void _searchChanged(String value) {
    final keyword = value.trim();
    searchTimer?.cancel();
    final generation = ++_searchGeneration;
    setState(() {
      query = keyword.toLowerCase();
      searchFailed = false;
      if (keyword.isEmpty) {
        searchResults = null;
        searchLoading = false;
      } else {
        searchResults = library.localSearch(keyword);
        searchLoading = keyword.runes.length >= 2;
      }
    });
    if (keyword.runes.length >= 2) {
      searchTimer = Timer(
        const Duration(milliseconds: 260),
        () => unawaited(_runSearch(keyword, generation)),
      );
    }
  }

  Future<void> _runSearch(String keyword, int generation) async {
    try {
      final results = await library
          .searchOnline(keyword)
          .timeout(const Duration(seconds: 12));
      if (!mounted ||
          generation != _searchGeneration ||
          query != keyword.toLowerCase()) {
        return;
      }
      setState(() {
        searchResults = results;
        searchLoading = false;
        searchFailed = false;
      });
    } catch (_) {
      if (!mounted || generation != _searchGeneration) return;
      setState(() {
        searchLoading = false;
        searchFailed = true;
      });
    }
  }

  void _submitSearch(String value) {
    final keyword = value.trim();
    search.text = keyword;
    FocusManager.instance.primaryFocus?.unfocus();
    unawaited(_changeSearches(SearchHistoryAction.add, keyword));
    searchTimer?.cancel();
    final generation = ++_searchGeneration;
    setState(() {
      query = keyword.toLowerCase();
      searchFailed = false;
      searchResults = keyword.isEmpty ? null : library.localSearch(keyword);
      searchLoading = keyword.isNotEmpty;
    });
    if (keyword.isNotEmpty) unawaited(_runSearch(keyword, generation));
  }

  void _clearSearch() {
    searchTimer?.cancel();
    _searchGeneration++;
    search.clear();
    setState(() {
      query = '';
      searchResults = null;
      searchLoading = false;
      searchFailed = false;
    });
  }

  void _retrySearch() {
    final keyword = search.text.trim();
    if (keyword.isEmpty) return;
    final generation = ++_searchGeneration;
    setState(() {
      searchLoading = true;
      searchFailed = false;
    });
    unawaited(_runSearch(keyword, generation));
  }

  Future<void> _showSearches() async {
    final selected = await showDialog<String>(
      context: context,
      animationStyle: TheaterMotion.panel(context),
      builder: (context) => ValueListenableBuilder<List<String>>(
        valueListenable: library.recentSearches,
        builder: (context, items, _) => AlertDialog(
          title: Text(context.zh('最近搜索', '最近搜尋')),
          content: items.isEmpty
              ? Text(context.zh('还没有搜索记录', '還沒有搜尋紀錄'))
              : SizedBox(
                  width: 360,
                  height: 320,
                  child: ListView.builder(
                    itemCount: items.length,
                    itemBuilder: (context, i) => ListTile(
                      title: Text(items[i]),
                      onTap: () => Navigator.pop(context, items[i]),
                      trailing: IconButton(
                        tooltip: context.zh('删除 ${items[i]}', '刪除 ${items[i]}'),
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => _changeSearches(
                          SearchHistoryAction.remove,
                          items[i],
                        ),
                      ),
                    ),
                  ),
                ),
          actions: [
            if (items.isNotEmpty)
              TextButton(
                onPressed: () => _changeSearches(SearchHistoryAction.clear),
                child: Text(context.zh('清空', '清空')),
              ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(context.zh('关闭', '關閉')),
            ),
          ],
        ),
      ),
    );
    if (selected != null && mounted) _submitSearch(selected);
  }

  Future<void> _refreshCharts() async {
    if (refreshing) return;
    setState(() => refreshing = true);
    lastRefresh = DateTime.now();
    final success = await library.refreshCharts();
    if (!mounted) return;
    setState(() {
      refreshing = false;
      refreshFailed = !success;
      if (success) {
        if (filter == _Filter.recommended) ranked = library.ranked();
        if (filter == _Filter.all) {
          final available = {for (final title in library.catalog) title.id};
          final retained = _allOrder.where(available.remove).toList();
          _allOrder = [...retained, ...(available.toList()..shuffle(_random))];
        }
      }
    });
  }

  Future<void> _watch(
    Drama drama,
    ImageProvider? poster, [
    Episode? selected,
    bool preferOffline = false,
  ]) async {
    if (enteringTheater) return;
    enteringTheater = true;
    try {
      if (!preferOffline &&
          library.canLoadEpisodes(drama) &&
          drama.fullEpisodes.isEmpty &&
          library.shouldRefreshSeries(drama.id)) {
        final messenger = ScaffoldMessenger.of(context);
        setState(() => loadingSeries = drama.id);
        final keep = selected?.id;
        try {
          drama = await hydrateHongguoSeries(drama);
          if (!mounted) return;
          library.adopt(drama);
          selected = keep == null
              ? null
              : drama.episodes
                    .where((episode) => episode.id == keep)
                    .firstOrNull;
        } catch (_) {
          if (!mounted) return;
          final cached = drama.episodes.any(
            (episode) =>
                episode.isFullLength ||
                episode.isPreview ||
                episode.playsHongguoApp,
          );
          if (!cached) {
            messenger.showSnackBar(
              SnackBar(
                content: Text(context.zh('暂时无法加载分集，请稍后重试', '暫時無法載入分集，請稍後重試')),
              ),
            );
            return;
          }
          messenger.showSnackBar(
            SnackBar(
              content: Text(context.zh('分集刷新失败，使用已缓存版本', '分集重新整理失敗，使用已快取版本')),
            ),
          );
        } finally {
          if (mounted) setState(() => loadingSeries = null);
        }
      }
      var episode = drama.startingIndex(
        selectedId: selected?.id,
        last: library.latestPlayable(drama),
      );
      if (episode == null) {
        final choice = await showPlayerSheet<EpisodeChoice>(
          context: context,
          rotated: false,
          sidePanel: true,
          builder: (_) => EpisodePicker(
            drama: drama,
            seasons: library.seasonsFor(drama),
            editionsFor: library.editionsFor,
            history: library.history,
            descriptionFor: library.descriptionFor,
            castFor: library.castFor,
          ),
        );
        if (!mounted || choice == null) return;
        if (drama.id != choice.season.id) poster = null;
        drama = choice.season;
        episode = choice.index;
        selected = drama.episodes[episode];
      }
      final initial = episode;
      try {
        final fullscreen = setTheaterFullscreen(true);
        if (!kIsWeb) {
          await fullscreen;
          if (mounted && playbackOnPhone(context)) {
            await setPhoneOrientation(PhoneOrientation.automatic);
          }
        } else {
          fullscreen.ignore();
        }
        if (!mounted) return;
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) {
              final theme = Theme.of(context);
              return Theme(
                data: theme.brightness == Brightness.dark
                    ? theme
                    : theaterTheme(
                        Brightness.dark,
                        null,
                        Palette.monet,
                        seed: theme.colorScheme.primary,
                      ),
                child: Theater(
                  library: library,
                  drama: drama,
                  initial: initial,
                  initialFile: selected,
                  preferOffline: preferOffline,
                  poster: poster,
                ),
              );
            },
          ),
        );
      } finally {
        if (mounted && playbackOnPhone(context)) {
          await setPhoneOrientation(PhoneOrientation.portrait);
        }
        final exit = setTheaterFullscreen(false);
        if (kIsWeb) {
          exit.ignore();
        } else {
          await exit;
        }
      }
    } finally {
      enteringTheater = false;
    }
    if (mounted && filter == _Filter.recommended) _setFilter(filter);
  }

  Future<void> _clear() async {
    final ok = await showDialog<bool>(
      context: context,
      animationStyle: TheaterMotion.panel(context),
      builder: (ctx) => AlertDialog(
        title: Text(ctx.zh('清空观看历史？', '清空觀看歷史？')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(ctx.zh('取消', '取消')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(ctx.zh('清空', '清空')),
          ),
        ],
      ),
    );
    if (ok == true) {
      await library.clearHistory();
      if (mounted) setState(() => ranked = library.ranked());
    }
  }

  List<Drama> _results(Iterable<Drama> titles) => titles
      .where((d) {
        final origin = library.publishers[d.id];
        if (filter == _Filter.live && origin != Publisher.hongguo ||
            filter == _Filter.comic && origin != Publisher.comic) {
          return false;
        }
        return !onlyFavorites || library.favorites.value.contains(d.id);
      })
      .toList(growable: false);

  Widget _catalog(BuildContext context, {required bool history}) {
    final seen = <String>{};
    final wide = MediaQuery.sizeOf(context).width >= 760;
    final insets = wide ? 36.0 : 16.0;
    final keyboardOpen =
        !history && MediaQuery.viewInsetsOf(context).bottom > 0;
    final searchField = SearchBar(
      controller: search,
      leading: const Icon(Icons.search_rounded),
      hintText: context.zh('搜索剧名或题材', '搜尋劇名或題材'),
      onChanged: _searchChanged,
      onSubmitted: _submitSearch,
      textInputAction: TextInputAction.search,
      trailing: [
        if (query.isNotEmpty)
          IconButton(
            tooltip: context.zh('清除搜索', '清除搜尋'),
            icon: const Icon(Icons.close_rounded),
            onPressed: _clearSearch,
          ),
        IconButton(
          tooltip: context.zh('最近搜索', '最近搜尋'),
          icon: const Icon(Icons.manage_search_rounded),
          onPressed: _showSearches,
        ),
      ],
    );
    Widget shelf(List<Drama> items) =>
        !history && searchLoading && items.isEmpty
        ? const SliverToBoxAdapter()
        : DramaShelf(
            library: library,
            columns: widget.preferences.columns,
            titles: items,
            history: history,
            loadingSeries: loadingSeries,
            onOpen: (drama, poster, episode) {
              if (!history && query.isNotEmpty) {
                unawaited(
                  _changeSearches(SearchHistoryAction.add, search.text),
                );
              }
              unawaited(_watch(drama, poster, episode));
            },
            emptyText: history
                ? context.zh('还没有观看记录', '還沒有觀看紀錄')
                : onlyFavorites
                ? context.zh('没有匹配的收藏', '沒有符合的收藏')
                : query.isNotEmpty
                ? context.zh('没有找到相关剧目', '沒有找到相關劇目')
                : context.zh('没有匹配的剧目', '沒有符合的劇目'),
          );
    final labels = [
      '全部',
      context.zh('猜你喜欢', '猜你喜歡'),
      context.zh('红果短剧', '紅果短劇'),
      context.zh('红果漫剧', '紅果漫劇'),
    ];
    return CustomScrollView(
      key: PageStorageKey(history ? 'history' : 'catalog'),
      scrollCacheExtent: const rendering.ScrollCacheExtent.pixels(150),
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            insets,
            wide ? 30 : 18,
            insets,
            wide ? 20 : 12,
          ),
          sliver: SliverToBoxAdapter(
            child: Row(
              children: [
                if (!history && MediaQuery.sizeOf(context).width >= 380) ...[
                  Image.asset(
                    'assets/brand/sableen.png',
                    width: 38,
                    height: 38,
                    cacheWidth: 96,
                    excludeFromSemantics: true,
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Text(
                    history
                        ? context.zh('历史纪录', '歷史紀錄')
                        : onlyFavorites
                        ? context.zh('我的收藏', '我的收藏')
                        : context.zh('剧场', '劇場'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      letterSpacing: -1.2,
                    ),
                  ),
                ),
                if (wide && !history) SizedBox(width: 300, child: searchField),
                if (!history)
                  IconButton(
                    tooltip: filter == _Filter.all && !onlyFavorites
                        ? context.zh('换一批', '換一批')
                        : refreshing
                        ? context.zh('正在刷新榜单', '正在重新整理榜單')
                        : refreshFailed
                        ? context.zh('榜单未更新，点击重试', '榜單未更新，點選重試')
                        : context.zh('刷新热榜', '重新整理熱門榜單'),
                    icon: Icon(
                      filter == _Filter.all && !onlyFavorites
                          ? Icons.shuffle_rounded
                          : Icons.refresh_rounded,
                    ),
                    onPressed: filter == _Filter.all && !onlyFavorites
                        ? () {
                            selectionFeedback();
                            setState(_shuffleAll);
                          }
                        : refreshing
                        ? null
                        : _refreshCharts,
                  ),
                if (!history)
                  IconButton(
                    tooltip: widget.preferences.columns == 2
                        ? context.zh('切换为单列', '切換為單列')
                        : context.zh('切换为双列', '切換為雙列'),
                    icon: Icon(
                      widget.preferences.columns == 2
                          ? Icons.view_agenda_outlined
                          : Icons.grid_view_rounded,
                    ),
                    onPressed: () => context.choosePreference(
                      widget.preferences,
                      'columns',
                      widget.preferences.columns == 2 ? '1' : '2',
                    ),
                  ),
                if (!history)
                  IconButton.filledTonal(
                    tooltip: onlyFavorites
                        ? context.zh('退出收藏', '退出收藏')
                        : context.zh('我的收藏', '我的收藏'),
                    isSelected: onlyFavorites,
                    icon: const Icon(Icons.bookmarks_outlined),
                    selectedIcon: const Icon(Icons.bookmarks_rounded),
                    onPressed: () {
                      selectionFeedback();
                      setState(() => onlyFavorites = !onlyFavorites);
                    },
                  ),
                if (history &&
                    (library.history.isNotEmpty || library.historyDamaged))
                  IconButton(
                    tooltip: context.zh('清空历史', '清空歷史'),
                    onPressed: _clear,
                    icon: const Icon(Icons.delete_outline),
                  ),
              ],
            ),
          ),
        ),
        if (history && (library.historyDamaged || library.writeFailed))
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(insets),
              child: Text(
                library.historyDamaged
                    ? context.zh('记录无法读取，清空历史后可重新记录。', '紀錄無法讀取，清空歷史後可重新記錄。')
                    : context.zh('记录未能保存到设备。', '紀錄未能儲存到裝置。'),
              ),
            ),
          ),
        if (!history)
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: insets),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!wide) ...[searchField, const SizedBox(height: 8)],
                  Wrap(
                    spacing: 5,
                    runSpacing: 2,
                    children: [
                      for (final item in _Filter.values)
                        ChoiceChip(
                          chipAnimationStyle: TheaterMotion.chip(context),
                          materialTapTargetSize: MaterialTapTargetSize.padded,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 6,
                          ),
                          labelPadding: const EdgeInsets.symmetric(
                            horizontal: 6,
                          ),
                          label: Text(labels[item.index]),
                          showCheckmark: false,
                          selected: filter == item,
                          onSelected: (_) {
                            selectionFeedback();
                            _setFilter(item);
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 4,
                    child: searchLoading
                        ? LinearProgressIndicator(
                            minHeight: 3,
                            semanticsLabel: context.zh('正在搜索', '正在搜尋'),
                          )
                        : null,
                  ),
                ],
              ),
            ),
          ),
        if (query.isNotEmpty && searchFailed)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      context.zh('网络搜索暂不可用，显示本机结果', '網路搜尋暫不可用，顯示本機結果'),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _retrySearch,
                    child: Text(context.zh('重试', '重試')),
                  ),
                ],
              ),
            ),
          ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            insets,
            0,
            insets,
            keyboardOpen ? 12 : TheaterNavigation.contentInset(context),
          ),
          sliver: history
              ? shelf([
                  for (final p in library.history)
                    if (seen.add(p.drama)) ?library.byId[p.drama],
                ])
              : query.isNotEmpty
              ? shelf(
                  _results([
                    for (final drama in searchResults ?? const <Drama>[])
                      library.byId[drama.id] ?? drama,
                  ]),
                )
              : filter == _Filter.recommended && !onlyFavorites
              ? FutureBuilder<List<Drama>>(
                  future: ranked,
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return SliverToBoxAdapter(
                        child: Center(
                          child: TextButton(
                            onPressed: () => _setFilter(filter),
                            child: Text(context.zh('重试推荐', '重試推薦')),
                          ),
                        ),
                      );
                    }
                    if (!snapshot.hasData) {
                      return const SliverToBoxAdapter(
                        child: Center(child: CircularProgressIndicator()),
                      );
                    }
                    return shelf(
                      _results(
                        snapshot.requireData.map(
                          (drama) => library.byId[drama.id] ?? drama,
                        ),
                      ),
                    );
                  },
                )
              : shelf(
                  _results(
                    filter == _Filter.all && !onlyFavorites
                        ? [for (final id in _allOrder) ?library.byId[id]]
                        : library.catalog,
                  ),
                ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.preferences,
    builder: (context, _) {
      final searchKeyboardOpen =
          tab == 0 && MediaQuery.viewInsetsOf(context).bottom > 0;
      final page = switch (tab) {
        0 => ListenableBuilder(
          listenable: Listenable.merge([
            library.favorites,
            library.catalogChanges,
          ]),
          builder: (context, _) => _catalog(context, history: false),
        ),
        1 => ListenableBuilder(
          listenable: library,
          builder: (context, _) => _catalog(context, history: true),
        ),
        2 => downloadsPage(
          library.downloadCatalog,
          (d, e) => _watch(library.byId[d.id] ?? d, null, e, true),
          bottomInset: TheaterNavigation.contentInset(context),
        ),
        _ => Settings(
          widget.preferences,
          bottomInset: TheaterNavigation.contentInset(context),
        ),
      };
      return Scaffold(
        body: SafeArea(
          child: Stack(
            children: [
              Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1060),
                  child: MotionIn(
                    key: ValueKey(tab),
                    from: const Offset(0, 16),
                    child: page,
                  ),
                ),
              ),
              if (!searchKeyboardOpen)
                Align(
                  alignment: Alignment.bottomCenter,
                  child: MotionIn(
                    from: const Offset(0, 12),
                    child: TheaterNavigation(
                      mode: widget.preferences.glass,
                      index: tab,
                      select: (index) {
                        if (tab == index) return;
                        FocusManager.instance.primaryFocus?.unfocus();
                        setState(() {
                          tab = index;
                          if (tab == 0 && filter == _Filter.recommended) {
                            ranked = library.ranked();
                          }
                        });
                      },
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}
