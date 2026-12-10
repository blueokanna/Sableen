import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sableen/design.dart';
import 'package:sableen/episode_swipe.dart';
import 'package:sableen/playback_chrome.dart';
import 'package:sableen/playback_window.dart';

void main() {
  test('Local landscape rotation also rotates system insets', () {
    final rotated = clockwisePlaybackViewport(
      const MediaQueryData(
        size: Size(400, 800),
        padding: EdgeInsets.fromLTRB(0, 38, 4, 16),
        viewInsets: EdgeInsets.only(bottom: 300),
      ),
    );
    expect(rotated.size, const Size(800, 400));
    expect(rotated.padding, const EdgeInsets.fromLTRB(38, 4, 16, 0));
    expect(rotated.viewInsets, const EdgeInsets.only(right: 300));
  });

  testWidgets('Episode swipes retain the video subtree and dispatch once', (
    tester,
  ) async {
    final steps = <int>[];
    const key = ValueKey('picture');
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(),
          child: EpisodeSwipe(
            picture: const ColoredBox(key: key, color: Colors.black),
            enabled: true,
            canStep: (step) => step == 1,
            onStep: (step) {
              if (step < 0) return false;
              steps.add(step);
              return true;
            },
          ),
        ),
      ),
    );

    final picture = find.byKey(key);
    final initialElement = tester.element(picture);
    final start = tester.getCenter(picture);
    final gesture = await tester.startGesture(start);
    await gesture.moveBy(const Offset(0, -26));
    await gesture.moveBy(const Offset(0, -130));
    await tester.pump();
    expect(tester.getCenter(picture).dy, lessThan(start.dy));
    expect(tester.element(picture), same(initialElement));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(steps, [1]);
    expect(tester.getCenter(picture), start);
    expect(tester.element(picture), same(initialElement));

    await tester.drag(picture, const Offset(0, 150));
    await tester.pumpAndSettle();
    expect(steps, [1]);
    expect(tester.getCenter(picture), start);
  });

  testWidgets('Reduced motion keeps the picture stationary during a swipe', (
    tester,
  ) async {
    var steps = 0;
    const key = ValueKey('picture');
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: EpisodeSwipe(
            picture: const ColoredBox(key: key, color: Colors.black),
            enabled: true,
            canStep: (_) => true,
            onStep: (_) {
              steps++;
              return true;
            },
          ),
        ),
      ),
    );
    final start = tester.getCenter(find.byKey(key));
    final gesture = await tester.startGesture(start);
    await gesture.moveBy(const Offset(0, -28));
    await gesture.moveBy(const Offset(0, -130));
    await tester.pump();
    expect(tester.getCenter(find.byKey(key)), start);
    await gesture.up();
    expect(steps, 1);
  });

  for (final size in const [Size(320, 640), Size(720, 360), Size(1000, 700)]) {
    testWidgets('Playback controls fit $size with scaled text', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      var activations = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: theaterTheme(Brightness.dark, null, Palette.monet),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(2)),
            child: child!,
          ),
          home: Scaffold(
            body: PlaybackChrome(
              visible: true,
              portrait: size.height > size.width,
              back: const BackButton(),
              actions: [
                for (var i = 0; i < 7; i++)
                  IconButton.filledTonal(
                    onPressed: () {},
                    icon: const Icon(Icons.more_horiz),
                  ),
              ],
              title: '十八岁太奶奶驾到重整家族荣耀第五季',
              episode: '第466集',
              onPickEpisode: () => activations++,
              settings: [
                TextButton(onPressed: () {}, child: const Text('1080×1920')),
              ],
              transport: Slider(value: .5, onChanged: (_) {}),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('选集'));
      expect(activations, 1);
      expect(find.byType(Slider).hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'Portrait controls stay near the bottom and keep landscape by the picture',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PlaybackChrome(
              visible: true,
              portrait: true,
              videoAspectRatio: 16 / 9,
              back: const BackButton(),
              onWatchLandscape: () {},
              onPickEpisode: () {},
              title: '横屏剧集',
              episode: '第1集',
              settings: const [],
              transport: Slider(value: .25, onChanged: (_) {}),
              actions: [
                IconButton(
                  onPressed: () {},
                  tooltip: '收藏',
                  icon: const Icon(Icons.bookmark_outline),
                ),
              ],
            ),
          ),
        ),
      );
      final picture = portraitWideVideoAlignment.inscribe(
        const Size(360, 202.5),
        const Rect.fromLTWH(0, 0, 360, 800),
      );
      final landscape = tester.getRect(
        find.widgetWithText(FilledButton, '横屏观看'),
      );
      final picker = tester.getRect(find.byTooltip('选集'));
      final favorite = tester.getRect(find.byTooltip('收藏'));
      expect(landscape.top, closeTo(picture.bottom + 8, 1));
      expect(picker.top, greaterThan(650));
      expect(favorite.right, greaterThan(320));
      expect(favorite.bottom, lessThan(picker.top));
      expect(tester.getRect(find.byType(Slider)).bottom, closeTo(788, 1));
      expect(tester.getTopLeft(find.byType(BackButton)).dy, lessThan(24));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'The playback menu opens above the bottom controls at large text',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 420);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      String? selected;
      await tester.pumpWidget(
        MaterialApp(
          theme: theaterTheme(Brightness.dark, null, Palette.monet),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(2)),
            child: child!,
          ),
          home: Scaffold(
            body: PlaybackChrome(
              visible: true,
              portrait: true,
              back: const BackButton(),
              onPickEpisode: () {},
              title: '十八岁太奶奶驾到，重整家族荣耀第五季',
              episode: '第466集',
              settings: const [],
              transport: Slider(value: .5, onChanged: (_) {}),
              actions: [
                PlaybackMenu<String>(
                  onOpened: () {},
                  onSelected: (value) => selected = value,
                  items: (_) => const [
                    PlaybackMenuAction(
                      value: 'fit',
                      label: '显示完整画面',
                      icon: Icons.aspect_ratio_rounded,
                    ),
                    PlaybackMenuAction(
                      value: 'pip',
                      label: '小窗播放',
                      icon: Icons.picture_in_picture_alt,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
      await tester.tap(find.byTooltip('更多播放设置'));
      await tester.pumpAndSettle();
      final pip = find.text('小窗播放');
      expect(pip.hitTestable(), findsOneWidget);
      expect(
        tester.getSize(find.byType(PopupMenuItem<String>).first).width,
        greaterThan(100),
      );
      await tester.tap(pip);
      await tester.pumpAndSettle();
      expect(selected, 'pip');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Player dialogs follow local landscape rotation', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 780);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    String? choice;
    await tester.pumpWidget(
      MaterialApp(
        theme: theaterTheme(Brightness.dark, null, Palette.monet),
        home: Scaffold(
          body: Center(
            child: RotatedBox(
              quarterTurns: 1,
              child: PlaybackMenu<String>(
                rotated: true,
                onOpened: () {},
                onSelected: (value) => choice = value,
                items: (context) {
                  expect(
                    MediaQuery.orientationOf(context),
                    Orientation.landscape,
                  );
                  return const [
                    PlaybackMenuAction(
                      value: 'fit',
                      label: '铺满画面',
                      icon: Icons.aspect_ratio_rounded,
                    ),
                  ];
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byTooltip('更多播放设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('铺满画面'));
    await tester.pumpAndSettle();
    expect(choice, 'fit');
    expect(tester.takeException(), isNull);
  });
}
