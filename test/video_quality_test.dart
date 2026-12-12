import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:sableen/playback_source.dart';
import 'package:sableen/src/rust/api/hongguo.dart';
import 'package:sableen/src/rust/api/library.dart';
import 'package:sableen/video_quality.dart';

class _PlayingVideo extends Fake implements Player {
  @override
  PlayerState get state => const PlayerState(width: 1920, height: 1080);
}

void main() {
  const file = VideoEncoding(
    width: 640,
    height: 360,
    url: 'https://cdn.example/preview.mp4',
    bytes: 1024,
    sha256: 'preview',
  );
  const episode = Episode(
    id: '12345',
    title: '第1集',
    url: 'https://cdn.example/preview.mp4',
    encodings: [file],
  );
  const tracks = [
    VideoTrack('1', null, null, w: 720, h: 1280),
    VideoTrack('2', null, null, w: 720, h: 1280),
    VideoTrack('3', null, null, w: 3840, h: 2160, albumart: true),
    VideoTrack('4', null, null, w: 1920, h: 1080, image: true),
  ];
  test('File and track choices exclude cover art and duplicate tracks', () {
    final choices = videoQualities(
      episode: episode,
      source: null,
      width: 720,
      height: 1280,
      tracks: tracks,
    );
    expect(choices.map((c) => c.shortEdge), [720, 360]);
    expect(choices.singleWhere((c) => c.selected).track?.id, '1');
    expect(choices.last.file, file);
  });

  test(
    'Unknown app dimensions never expose preview files as full episodes',
    () {
      const preview = Episode(
        id: '12345',
        title: '第1集',
        url: 'https://cdn.example/preview.mp4',
        page: 'https://hongguoduanju.com/player/1',
        bytes: 1024,
        sha256: 'preview',
        durationMs: 3000,
        listedMs: 60000,
        encodings: [file],
      );
      expect(
        videoQualities(
          episode: preview,
          source: const PlaybackSource('http://127.0.0.1/'),
          width: 720,
          height: 1280,
          tracks: tracks,
        ),
        isEmpty,
      );
    },
  );

  testWidgets(
    'Portrait app streams replace preview choices at large text sizes',
    (tester) async {
      const source = PlaybackSource(
        'http://127.0.0.1/',
        selected: 720,
        qualities: [
          HongguoQuality(width: 1080, height: 1920),
          HongguoQuality(width: 720, height: 1280),
        ],
      );
      final choices = videoQualities(
        episode: episode,
        source: source,
        width: 720,
        height: 1280,
        tracks: tracks,
      );
      expect(choices.map((c) => c.shortEdge), [1080, 720]);
      expect(choices.singleWhere((c) => c.selected).size, '720×1280');
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(2)),
              child: QualityPicker(choices: choices, current: '720×1280'),
            ),
          ),
        ),
      );
      expect(find.text('1080P').hitTestable(), findsOneWidget);
      expect(find.text('360P'), findsNothing);
      expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('All five quality rows fit above phone navigation insets', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 3.5;
    tester.view.physicalSize = const Size(1272, 2772);
    tester.view.padding = const FakeViewPadding(top: 140, bottom: 112);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetPadding);
    const source = PlaybackSource(
      'http://127.0.0.1/',
      selected: 1080,
      qualities: [
        HongguoQuality(width: 1920, height: 1080),
        HongguoQuality(width: 1280, height: 720),
        HongguoQuality(width: 960, height: 540),
        HongguoQuality(width: 854, height: 480),
        HongguoQuality(width: 640, height: 360),
      ],
    );
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: SizedBox())),
    );
    final selection = showVideoQuality(
      context: tester.element(find.byType(Scaffold)),
      player: _PlayingVideo(),
      episode: episode,
      source: source,
      rotated: false,
    );
    await tester.pumpAndSettle();
    for (final choice in source.qualities) {
      final row = find.byKey(ValueKey('quality-${choice.height}'));
      expect(row.hitTestable(), findsOneWidget);
      expect(
        tester.getBottomLeft(row).dy,
        lessThanOrEqualTo((2772 - 112) / 3.5),
      );
    }
    await tester.tap(find.text('360P'));
    await tester.pumpAndSettle();
    expect((await selection)?.size, '640×360');
  });

  testWidgets(
    'A single source lists its actual dimensions without synthetic tiers',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: QualityPicker(
              choices: [QualityChoice(854, 480, selected: true)],
              current: '854×480',
            ),
          ),
        ),
      );
      expect(find.textContaining('854×480'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_rounded), findsNothing);
    },
  );
}
