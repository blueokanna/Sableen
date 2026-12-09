import 'package:flutter_test/flutter_test.dart';
import 'package:sableen/playback_stall.dart';

void main() {
  test('buffer growth and playhead movement restart the stall deadline', () {
    final stall = PlaybackStall();
    StallAction tick(int time, int position, int buffer) => stall.observe(
      Duration(seconds: time),
      Duration(seconds: position),
      Duration(seconds: buffer),
    );

    expect(tick(0, 0, 0), StallAction.wait);
    expect(tick(7, 0, 2), StallAction.wait);
    expect(tick(14, 1, 2), StallAction.wait);
    expect(tick(21, 1, 1), StallAction.wait);
    expect(tick(22, 1, 2), StallAction.reopen);
  });

  test('pause and seek reset the deadline and retries are bounded', () {
    final stall = PlaybackStall();
    StallAction tick(int time) =>
        stall.observe(Duration(seconds: time), Duration.zero, Duration.zero);

    expect(tick(0), StallAction.wait);
    stall.suspend();
    expect(tick(60), StallAction.wait);
    expect(tick(68), StallAction.reopen);
    expect(tick(70), StallAction.wait);
    expect(tick(78), StallAction.reopen);
    expect(tick(80), StallAction.wait);
    expect(tick(88), StallAction.stop);
  });
}
