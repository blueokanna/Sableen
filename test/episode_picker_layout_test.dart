import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sableen/design.dart';
import 'package:sableen/episode_picker.dart';
import 'package:sableen/src/rust/api/library.dart';

void main() {
  final episodes = [
    for (var i = 1; i <= 90; i++)
      Episode(id: '77061127263045$i', title: '第$i集', url: ''),
  ];
  final drama = Drama(
    id: '7706110640078736408',
    title: '十八岁太奶奶驾到，重整家族荣耀第五季',
    tags: const ['都市'],
    episodeCount: 90,
    publishedIds: [for (final episode in episodes) episode.id],
    episodes: episodes,
  );
  final alternative = Drama(
    id: 'fr-edition',
    title: drama.title,
    tags: drama.tags,
    episodeCount: drama.episodeCount,
    publishedIds: drama.publishedIds,
    episodes: drama.episodes,
  );

  for (final scale in [1.0, 2.0]) {
    testWidgets('Episode picker lays out at 320dp and ${scale}x text', (
      tester,
    ) async {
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
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Scaffold(
            body: SizedBox(
              height: 500,
              child: EpisodePicker(
                drama: drama,
                current: 0,
                descriptionFor: (_) => '剧目简介',
                editionsFor: (_) => [drama, alternative],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(
        tester.getTopLeft(find.text(drama.title)).dy,
        greaterThanOrEqualTo(20),
      );
      expect(find.text('第1集'), findsWidgets);
      expect(find.text('按需播放'), findsWidgets);
      final range = find.text('1–15');
      final rangeArrow = find.byIcon(Icons.expand_more_rounded);
      expect(
        tester.getRect(rangeArrow).left,
        greaterThan(tester.getRect(range).right),
      );
      final firstEpisode = find.widgetWithText(ListTile, '第1集').first;
      final episodeArrow = find.descendant(
        of: firstEpisode,
        matching: find.byIcon(Icons.play_arrow_rounded),
      );
      expect(
        tester.getCenter(episodeArrow).dx,
        greaterThan(tester.getCenter(firstEpisode).dx),
      );
      await tester.tap(find.text('FlickReels 90 集'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ChoiceChip>(
              find.widgetWithText(ChoiceChip, 'FlickReels 90 集'),
            )
            .selected,
        isTrue,
      );

      await tester.tap(find.byTooltip('复制剧名'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('The episode list remains reachable below a tall header', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: theaterTheme(Brightness.light, null, Palette.monet),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(2)),
          child: child!,
        ),
        home: Scaffold(
          body: SizedBox(
            width: 320,
            height: 170,
            child: EpisodePicker(
              drama: drama,
              current: 0,
              seasons: [drama, alternative],
              descriptionFor: (_) => '剧目简介',
              editionsFor: (_) => [drama, alternative],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('第1集'), 100);
    expect(find.text('第1集').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
