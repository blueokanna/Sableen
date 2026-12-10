import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sableen/danmaku.dart';
import 'package:sableen/design.dart';
import 'package:sableen/drama_shelf.dart';
import 'package:sableen/home.dart';
import 'package:sableen/library.dart';
import 'package:sableen/playback_shortcuts.dart';
import 'package:sableen/preferences.dart';
import 'package:sableen/src/rust/api/discovery.dart'
    show PublicSearch, PublicTitle;
import 'package:sableen/src/rust/api/library.dart'
    show Candidate, Drama, Episode, Progress;
import 'package:sableen/src/rust/api/theater.dart'
    show DanmakuCue, SearchHistoryAction;
import 'package:sableen/src/rust/frb_generated.dart';
import 'package:sableen/theater_navigation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Disk extends Fake implements SharedPreferencesAsync {
  final values = <String, String>{};
  final lists = <String, List<String>>{};
  final writeErrors = <StateError>[];
  @override
  Future<void> setString(String key, String value) async {
    if (writeErrors.isNotEmpty) throw writeErrors.removeAt(0);
    values[key] = value;
  }

  @override
  Future<String?> getString(String key) async => values[key];

  @override
  Future<void> setStringList(String key, List<String> value) async {
    lists[key] = List.of(value);
  }
}

class _DiscoveryApi extends Fake implements RustLibApi {
  final packed = <List<Progress>>[];
  String? searchQuery;

  @override
  Future<String> crateApiDiscoveryFetchPublicSearch({
    required String query,
    required int page,
  }) async {
    searchQuery = '$query:$page';
    return '{}';
  }

  @override
  Future<PublicSearch> crateApiDiscoveryDecodePublicSearch({
    required String json,
  }) async => const PublicSearch(
    query: '我只想当纨绔',
    page: 1,
    total: 1,
    pages: 1,
    hasMore: false,
    titles: [
      PublicTitle(
        id: '7692348059732151321',
        title: '我只想当纨绔，却成一代权臣',
        tags: ['古装', '权谋'],
        cover: null,
        description: '权谋逆袭',
        episodeCount: 488,
        guestKeys: [],
        comic: false,
      ),
    ],
  );

  @override
  Future<Uint8List> crateApiLibraryPackHistory({
    required List<Progress> entries,
  }) async {
    packed.add(entries);
    return Uint8List(0);
  }

  @override
  Future<List<String>> crateApiLibraryDiscoverTitles({
    required List<Candidate> candidates,
    required List<Progress> entries,
    required int now,
    required List<String> popular,
    required int seed,
  }) async => [for (final title in candidates) title.id];

  @override
  Future<String> crateApiDiscoveryFetchPublicCharts() async =>
      throw StateError('Offline');

  @override
  Future<List<DanmakuCue>> crateApiTheaterParseDanmaku({
    required String json,
  }) async => json == '[{"time_ms":100,"text":"测试"}]'
      ? [const DanmakuCue(timeMs: 100, text: '测试')]
      : throw const FormatException('Unexpected test comments');

  @override
  Future<List<String>> crateApiTheaterUpdateSearchHistory({
    required List<String> history,
    required SearchHistoryAction action,
    required String keyword,
  }) async => switch (action) {
    SearchHistoryAction.add => [
      keyword,
      ...history.where((entry) => entry != keyword),
    ],
    SearchHistoryAction.remove =>
      history.where((entry) => entry != keyword).toList(),
    SearchHistoryAction.clear => const [],
  };
}

void main() {
  final api = _DiscoveryApi();
  setUpAll(() => RustLib.initMock(api: api));

  testWidgets(
    'Motion keeps the active editor mounted and honors reduced motion',
    (tester) async {
      Future<void> show({required bool reduced}) => tester.pumpWidget(
        MaterialApp(
          key: ValueKey(reduced),
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: const Scaffold(
              body: MotionIn(from: Offset(0, 16), child: TextField()),
            ),
          ),
        ),
      );

      final editor = find.byType(EditableText);
      await show(reduced: false);
      final active = tester.state<EditableTextState>(editor);
      final start = tester.getTopLeft(editor).dy;
      await tester.pump(const Duration(milliseconds: 80));
      final moving = tester.getTopLeft(editor).dy;
      await tester.pumpAndSettle();
      final settled = tester.getTopLeft(editor).dy;
      expect(moving, lessThan(start));
      expect(moving, greaterThan(settled));
      expect(tester.state<EditableTextState>(editor), same(active));

      await show(reduced: true);
      expect(tester.getTopLeft(editor).dy, settled);
    },
  );

  testWidgets(
    'A chart title updates from episode lookup to on-demand playback',
    (tester) async {
      const title = Drama(
        id: '7706110640078736408',
        title: '热榜漫剧',
        tags: ['漫剧'],
        episodeCount: 1,
        episodes: [],
      );
      const episode = Episode(id: '7706112726304558105', title: '第1集', url: '');
      final disk = _Disk();
      final library = Library(disk)
        ..dramas = const [title]
        ..byId = {title.id: title}
        ..publishers = {title.id: Publisher.comic};
      await tester.pumpWidget(
        MaterialApp(
          theme: theaterTheme(Brightness.light, null, Palette.monet),
          home: Home(library: library, preferences: Preferences(disk)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('打开加载分集'), findsOneWidget);
      expect(find.text('暂无片源'), findsNothing);

      library.adopt(
        Drama(
          id: title.id,
          title: title.title,
          tags: title.tags,
          episodeCount: title.episodeCount,
          publishedIds: [episode.id],
          episodes: [episode],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('按需播放 1 集'), findsOneWidget);
      expect(find.text('打开加载分集'), findsNothing);
    },
  );

  test('Remote search adds a keyword title to the local catalog', () async {
    final library = Library(_Disk());
    final results = await library.searchOnline('我只想当纨绔');
    expect(api.searchQuery, '我只想当纨绔:1');
    expect(results.first.title, '我只想当纨绔，却成一代权臣');
    expect(library.byId['7692348059732151321']?.episodeCount, 488);
  });

  testWidgets('The theater gives the search keyboard its own space', (
    tester,
  ) async {
    final disk = _Disk();
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpWidget(
      MaterialApp(
        home: Home(library: Library(disk), preferences: Preferences(disk)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(TheaterNavigation), findsOneWidget);

    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    expect(find.byType(SearchBar), findsOneWidget);
    expect(find.byType(TheaterNavigation), findsNothing);

    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(find.byType(TheaterNavigation), findsOneWidget);
  });

  test('Progress writes coalesce the latest snapshot and persist a subsequent clear', () async {
    final library = Library(_Disk());
    api.packed.clear();
    for (var i = 1; i <= 512; i++) {
      library.record(
        Progress(
          drama: 'one',
          episode: 'ep',
          positionMs: i,
          watchedMs: i,
          durationMs: 1000,
          updated: i,
          completed: false,
        ),
      );
    }
    await library.pendingWrites;
    expect(api.packed.single.single.watchedMs, 512);
    await library.clearHistory();
    expect(api.packed.length, 2);
    expect(api.packed.last, isEmpty);
  });

  testWidgets('Applying timed comments returns the imported cues', (
    tester,
  ) async {
    DanmakuSettings? settings;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async =>
                  settings = await showDialog<DanmakuSettings>(
                    context: context,
                    builder: (_) =>
                        const DanmakuSettingsDialog(initial: DanmakuSettings()),
                  ),
              child: const Text('Open comments'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open comments'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField),
      '[{"time_ms":100,"text":"测试"}]',
    );
    await tester.tap(find.text('应用'));
    await tester.pumpAndSettle();
    expect(settings?.cues.single.text, '测试');
  });

  test(
    'Favorite writes preserve order, survive restart and recover from an error',
    () async {
      final disk = _Disk();
      final library = Library(disk);
      await Future.wait([
        library.toggleFavorite('short'),
        library.toggleFavorite('comic'),
        library.toggleFavorite('short'),
      ]);
      expect(library.favorites.value, {'comic'});
      disk.writeErrors.add(StateError('Storage is unavailable'));
      await expectLater(library.toggleFavorite('comic'), throwsStateError);
      expect(library.favorites.value, {'comic'});
      await library.toggleFavorite('short');
      final restored = Library(disk);
      await restored.restoreFavorites();
      expect(restored.favorites.value, {'comic', 'short'});
    },
  );

  testWidgets('Favorites combine with the genre query and publisher filter', (
    tester,
  ) async {
    final disk = _Disk();
    final library = Library(disk);
    const drama = Drama(
      id: 's',
      title: '第一部剧',
      tags: ['Adventure'],
      episodes: [],
    );
    const comic = Drama(
      id: 'c',
      title: '第一部漫劇',
      tags: ['Adventure'],
      episodes: [],
    );
    library.dramas = [drama, comic];
    library.byId = {'s': drama, 'c': comic};
    library.publishers = {'s': Publisher.hongguo, 'c': Publisher.comic};
    library.posters = {
      's': 'assets/brand/sableen.png',
      'c': 'assets/brand/sableen.png',
    };
    await tester.pumpWidget(
      MaterialApp(
        locale: hant,
        supportedLocales: const [hans, hant],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Home(library: library, preferences: Preferences(disk)),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '猜你喜歡'))
          .selected,
      isTrue,
    );
    await tester.tap(find.byTooltip('收藏劇目').first);
    await tester.pumpAndSettle();
    expect(library.favorites.value, {'s'});
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.widgetWithText(FilterChip, '收藏'), findsNothing);
    final editor = tester.state<EditableTextState>(find.byType(EditableText));
    await tester.tap(find.byTooltip('我的收藏'));
    await tester.enterText(find.byType(SearchBar), 'ADVENTURE');
    await tester.pumpAndSettle();
    expect(find.text(drama.title), findsOneWidget);
    expect(find.text(comic.title), findsNothing);
    await tester.tap(find.widgetWithText(ChoiceChip, '紅果漫劇'));
    await tester.pumpAndSettle();
    expect(
      tester.state<EditableTextState>(find.byType(EditableText)),
      same(editor),
    );
    expect(find.text(drama.title), findsNothing);
    expect(find.text('沒有符合的收藏'), findsOneWidget);
  });

  testWidgets(
    'All shuffles the whole catalog and keeps its order across layout changes',
    (tester) async {
      final disk = _Disk();
      final library = Library(disk);
      library.dramas = [
        for (var i = 0; i < 8; i++)
          Drama(id: '$i', title: '剧目 $i', tags: const [], episodes: const []),
      ];
      library.byId = {for (final title in library.dramas) title.id: title};
      await tester.pumpWidget(
        MaterialApp(
          home: Home(library: library, preferences: Preferences(disk)),
        ),
      );
      await tester.pumpAndSettle();
      List<String> order() => tester
          .widget<DramaShelf>(find.byType(DramaShelf))
          .titles
          .map((title) => title.id)
          .toList();
      await tester.tap(find.widgetWithText(ChoiceChip, '全部'));
      await tester.pumpAndSettle();
      final first = order();
      expect(first, unorderedEquals(library.byId.keys));
      await tester.tap(find.byTooltip('切换为单列'));
      await tester.pumpAndSettle();
      expect(order(), first);
      await tester.tap(find.byTooltip('换一批'));
      await tester.pumpAndSettle();
      expect(order(), unorderedEquals(first));
      expect(order().first, isNot(first.first));
    },
  );

  testWidgets('A submitted recent search can be reused and cleared', (
    tester,
  ) async {
    final disk = _Disk();
    final library = Library(disk);
    await tester.pumpWidget(
      MaterialApp(
        home: Home(library: library, preferences: Preferences(disk)),
      ),
    );
    await tester.pumpAndSettle();
    final bar = find.byType(SearchBar);
    await tester.enterText(bar, '家庭');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.enterText(bar, '悬疑');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(disk.lists.values.single, ['悬疑', '家庭']);
    await tester.tap(find.byTooltip('最近搜索'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('家庭'));
    await tester.pumpAndSettle();
    expect(find.text('家庭'), findsOneWidget);
    expect(library.recentSearches.value, ['家庭', '悬疑']);
    await tester.tap(find.byTooltip('最近搜索'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('删除 悬疑'));
    await tester.pumpAndSettle();
    expect(library.recentSearches.value, ['家庭']);
    await tester.tap(find.text('清空'));
    await tester.pumpAndSettle();
    expect(disk.lists.values.single, isEmpty);
  });

  testWidgets(
    'Playback keys distinguish a held key from another episode step',
    (tester) async {
      final episodes = <int>[];
      final seeks = <int>[];
      var toggles = 0;
      var fullscreenToggles = 0;
      var pickerToggles = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: PlaybackShortcuts(
            onToggle: () => toggles++,
            onEpisode: episodes.add,
            onSeek: seeks.add,
            onFullscreen: () => fullscreenToggles++,
            onPicker: () => pickerToggles++,
            child: const SizedBox(),
          ),
        ),
      );
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.space);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(toggles, 1);
      expect(fullscreenToggles, 1);
      expect(pickerToggles, 1);
      expect(episodes, [1, -1]);
      expect(seeks, [-10000, 10000]);
    },
  );

  testWidgets('Glass follows the content directly under the bottom bar', (
    tester,
  ) async {
    final boundary = GlobalKey();
    final controller = ScrollController();
    addTearDown(controller.dispose);
    for (final brightness in Brightness.values) {
      for (final mode in [Glass.aero, Glass.liquid]) {
        final theme = theaterTheme(brightness, null, Palette.monet);
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: Center(
                child: RepaintBoundary(
                  key: boundary,
                  child: SizedBox(
                    width: 360,
                    height: 300,
                    child: Stack(
                      children: [
                        ListView(
                          controller: controller,
                          padding: EdgeInsets.zero,
                          children: const [
                            SizedBox(
                              height: 220,
                              child: ColoredBox(color: Colors.blue),
                            ),
                            SizedBox(
                              height: 100,
                              child: ColoredBox(color: Color(0xffff0000)),
                            ),
                            SizedBox(
                              height: 100,
                              child: ColoredBox(color: Color(0xff00ff00)),
                            ),
                            SizedBox(
                              height: 100,
                              child: ColoredBox(color: Colors.white),
                            ),
                            SizedBox(
                              height: 100,
                              child: ColoredBox(color: Colors.black),
                            ),
                          ],
                        ),
                        Align(
                          alignment: Alignment.bottomCenter,
                          child: TheaterNavigation(
                            mode: mode,
                            index: 0,
                            select: (_) {},
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        Future<Color> sample(double offset, {int x = 180, int y = 263}) async {
          controller.jumpTo(offset);
          await tester.pumpAndSettle();
          final layer =
              boundary.currentContext!.findRenderObject()
                  as RenderRepaintBoundary;
          final pixels = await tester.runAsync(() async {
            final image = await layer.toImage();
            try {
              return await image.toByteData(format: ui.ImageByteFormat.rawRgba);
            } finally {
              image.dispose();
            }
          });
          // Inside the transparent bar, between two destination icons.
          final start = 4 * (y * 360 + x);
          return Color.fromARGB(
            255,
            pixels!.getUint8(start),
            pixels.getUint8(start + 1),
            pixels.getUint8(start + 2),
          );
        }

        final red = await sample(0);
        final green = await sample(100);
        expect(red.r - green.r, greaterThan(18 / 255), reason: mode.name);
        expect(green.g - red.g, greaterThan(18 / 255), reason: mode.name);
        expect(
          await sample(0, x: 14, y: 226),
          const Color(0xffff0000),
          reason: 'The upper corner is outside the stadium',
        );
        for (final offset in [200.0, 300.0]) {
          final bg = await sample(offset, y: 274);
          final a = theme.colorScheme.onSurface.computeLuminance(),
              b = bg.computeLuminance();
          expect(
            a > b ? (a + .05) / (b + .05) : (b + .05) / (a + .05),
            greaterThanOrEqualTo(4.5),
            reason:
                '$mode $brightness at $offset: $bg vs ${theme.colorScheme.onSurface} on ${theme.colorScheme.surface}',
          );
        }
      }
    }
  });
  testWidgets(
    'High contrast makes Liquid opaque and reduced motion disables tab animation',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              highContrast: true,
              disableAnimations: true,
            ),
            child: Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: TheaterNavigation(
                  mode: Glass.liquid,
                  index: 0,
                  select: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      final root = find.byType(TheaterNavigation);
      expect(
        find.descendant(of: root, matching: find.byType(BackdropFilter)),
        findsNothing,
      );
      expect(
        tester
            .widget<NavigationBar>(find.byType(NavigationBar))
            .animationDuration,
        Duration.zero,
      );
    },
  );
  testWidgets(
    'Compact and wide layouts expose history and persist the chosen glass',
    (tester) async {
      final disk = _Disk();
      final settings = Preferences(disk);
      final library = Library(disk);
      addTearDown(() => tester.view.resetPhysicalSize());
      addTearDown(() => tester.view.resetDevicePixelRatio());
      tester.view.devicePixelRatio = 1;
      for (final width in [360.0, 1280.0]) {
        tester.view.physicalSize = Size(width, 760);
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey(width),
            locale: hant,
            supportedLocales: const [hans, hant],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            theme: theaterTheme(Brightness.light, null, Palette.monet),
            home: Home(library: library, preferences: settings),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('紅果短劇'), findsOneWidget);
        expect(find.text('紅果漫劇'), findsOneWidget);
        expect(find.text('沒有符合的劇目'), findsOneWidget);
        expect(find.text('猜你喜歡'), findsOneWidget);
        expect(find.byType(NavigationDestination), findsNWidgets(4));
        await settings.save('glass', 'aero');
        await tester.pumpAndSettle();
        final bar = tester.getRect(find.byType(NavigationBar));
        expect(bar.width, width == 360 ? 336 : 480);
        expect(bar.height, 66);
        expect(bar.center.dx, width / 2);
        expect(bar.bottom, 750);
        await tester.tap(find.text('歷史紀錄'));
        await tester.pumpAndSettle();
        expect(find.text('還沒有觀看紀錄'), findsOneWidget);
        await tester.tap(find.text('設定'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('導覽列材質'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('高斯模糊'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('劇場佈局'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(SimpleDialog),
            matching: find.text('一列'),
          ),
        );
        await tester.pumpAndSettle();
        final restored = Preferences(disk);
        await restored.restore();
        expect(restored.glass, Glass.blur);
        expect(restored.columns, 1);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets('Theater and settings stay usable at 320dp with 2x text', (
    tester,
  ) async {
    final disk = _Disk();
    final settings = Preferences(disk);
    final library = Library(disk);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 720);
    await tester.pumpWidget(
      MaterialApp(
        theme: theaterTheme(Brightness.light, null, Palette.monet),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(2)),
          child: child!,
        ),
        home: Home(library: library, preferences: settings),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('剧场布局'), findsOneWidget);
  });
}
