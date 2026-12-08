import 'package:flutter_test/flutter_test.dart';
import 'package:sableen/publisher_stream.dart';

void main() {
  final playlist = Uri.parse(
    'https://zshipricf.farsunpteltd.net/playlet-hls/episode.m3u8?token=playlist',
  );
  const text = '''#EXTM3U
#EXT-X-VERSION:3
#EXT-X-TARGETDURATION:10
#EXT-X-MEDIA-SEQUENCE:0
#EXTINF:10.000000,
first.ts?token=first
#EXTINF:5.480000,
second.ts?token=second
#EXT-X-ENDLIST
''';

  test('Validates duration and resolves the signed segments in order', () {
    final segments = parsePublisherSegments(text, playlist, 15480);
    expect(segments.map((segment) => segment.path), [
      '/playlet-hls/first.ts',
      '/playlet-hls/second.ts',
    ]);
    expect(segments.map((segment) => segment.query), [
      'token=first',
      'token=second',
    ]);
  });

  test(
    'Rejects previews, broken segment sequences and unsupported playlists',
    () {
      expect(
        () => parsePublisherSegments(text, playlist, 120000),
        throwsFormatException,
      );
      for (final invalid in [
        text.replaceFirst('#EXT-X-ENDLIST', ''),
        text.replaceFirst('#EXTINF:5.480000,\n', ''),
        text.replaceFirst('second.ts', 'first.ts'),
        text.replaceFirst('second.ts', 'https://example.org/second.ts'),
        text.replaceFirst('second.ts', '../second.ts'),
        text.replaceFirst('second.ts', 'second.m3u8'),
        text.replaceFirst('#EXTINF:5.480000,', '#EXT-X-KEY:METHOD=AES-128'),
      ]) {
        expect(
          () => parsePublisherSegments(invalid, playlist, 15480),
          throwsFormatException,
          reason: invalid,
        );
      }
    },
  );
}
