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
    title: '搭讪之王',
    tags: const ['都市'],
    episodeCount: 90,
    publishedIds: [for (final episode in episodes) episode.id],
    episodes: episodes,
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
              height: 680,
              child: EpisodePicker(drama: drama, current: 0),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('第1集'), findsWidgets);
      expect(find.text('按需取流'), findsWidgets);

      await tester.tap(find.byTooltip('复制剧名'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
