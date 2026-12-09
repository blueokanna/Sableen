import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sableen/playback_deadline.dart';

void main() {
  test('only late native handles are revoked by the deadline', () async {
    final released = <String>[];
    Future<void> release(String handle) async => released.add(handle);
    final lateHandle = Completer<String>();
    await expectLater(
      lateHandle.future.withPlaybackDeadline(Duration.zero, release),
      throwsA(isA<TimeoutException>()),
    );
    lateHandle.complete('expired');
    expect(
      await Future.value('active').withPlaybackDeadline(Duration.zero, release),
      'active',
    );
    expect(released, ['expired']);

    final failing = Completer<String>();
    await expectLater(
      failing.future.withPlaybackDeadline(
        Duration.zero,
        (_) => throw StateError('cleanup failed'),
      ),
      throwsA(isA<TimeoutException>()),
    );
    failing.complete('late');
    await Future<void>.delayed(Duration.zero);
  });
}
