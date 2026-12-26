import 'dart:io';

import 'package:ember/hw/leds.dart';
import 'package:ember/hw/raw.dart';
import 'package:ember/hw/sim.dart';
import 'package:ember/hw/worker.dart';
import 'package:flutter_test/flutter_test.dart';

// Everything the worker is sent is a top-level function: it runs in another
// isolate, which has its own copy of these.
RawHw _open() => SimHw();

RawHw _broken() => throw const HwException('ember_hw.dll could not be opened');

var _calls = 0;

/// How many calls this isolate has answered: it counts up for as long as
/// the same isolate is the one answering.
int _count(RawHw hw, void _) => ++_calls;

/// A firmware call that does not come back for [ms] milliseconds. The
/// isolate is blocked for all of it, as it is inside a real driver.
int _hang(RawHw hw, int ms) {
  sleep(Duration(milliseconds: ms));
  return ms;
}

String _fail(RawHw hw, String words) => throw HwException(words, 5);

Object _unsendable(RawHw hw, void _) =>
    throw StateError('not a hardware error');

bool _elevated(RawHw hw, void _) => hw.elevated;

void main() {
  test(
    'one isolate answers every call, with the hardware opened once',
    () async {
      final worker = HwWorker(_open);
      addTearDown(worker.close);
      expect(await worker.run(_count, null), 1);
      expect(await worker.run(_count, null), 2);
      expect(
        await worker.run(_count, null, timeout: const Duration(seconds: 5)),
        3,
      );
      expect(await worker.run(_elevated, null), isTrue);
      expect(worker.started, 1);
      // This isolate's own count is untouched: the work was done elsewhere.
      expect(_calls, 0);
    },
  );

  test('a light goes there and comes back changed', () async {
    final worker = HwWorker(_open);
    addTearDown(worker.close);
    final state = await worker.run(readLeds, null);
    final link = state.link;
    var skull = state.zones[1];
    skull = await worker.run(setIndicator, (link, skull, Indicator.software));
    skull = await worker.run(setItems, (link, skull, {3: 1, 4: 2, 5: 3}));
    expect((skull.indicator, skull.rgb), (Indicator.software, 0x010203));
    final all = [for (final zone in state.zones) (zone, Indicator.off)];
    expect(await worker.run(setIndicators, (link, all)), hasLength(5));
    final after = await worker.run(readLeds, null);
    expect(after.zones.map((z) => z.indicator), everyElement(Indicator.off));
  });

  test('a call that hangs is given up, and the next one is answered by a '
      'fresh isolate', () async {
    final worker = HwWorker(_open);
    addTearDown(worker.close);
    expect(await worker.run(_count, null), 1);

    final asked = Stopwatch()..start();
    await expectLater(
      worker.run(_hang, 4000, timeout: const Duration(milliseconds: 150)),
      throwsA(
        isA<HwTimeout>().having(
          (e) => '$e',
          'words',
          contains('did not answer'),
        ),
      ),
    );
    // Given up at its time, not when the stuck call came back.
    expect(asked.elapsedMilliseconds, lessThan(2000));

    // The stuck isolate is left behind; a new one answers, from one again.
    expect(
      await worker.run(_count, null, timeout: const Duration(seconds: 5)),
      1,
    );
    expect(await worker.run(_count, null), 2);
    expect(worker.started, 2);
  });

  test('whatever waited behind a call that hangs fails with it', () async {
    final worker = HwWorker(_open);
    addTearDown(worker.close);
    final stuck = worker.run(
      _hang,
      4000,
      timeout: const Duration(milliseconds: 150),
    );
    final behind = worker.run(_count, null);
    await expectLater(stuck, throwsA(isA<HwTimeout>()));
    await expectLater(behind, throwsA(isA<HwTimeout>()));
    expect(await worker.run(_count, null), 1);
  });

  test('a call that fails says why, and the isolate goes on', () async {
    final worker = HwWorker(_open);
    addTearDown(worker.close);
    await expectLater(
      worker.run(_fail, 'The firmware refused the call'),
      throwsA(
        isA<HwException>()
            .having(
              (e) => e.message,
              'message',
              'The firmware refused the call',
            )
            .having((e) => e.detail, 'detail', 5),
      ),
    );
    await expectLater(worker.run(_unsendable, null), throwsA(anything));
    expect(await worker.run(_count, null), 1);
    expect(worker.started, 1);
  });

  test(
    'hardware that cannot be opened fails each call in plain words',
    () async {
      final worker = HwWorker(_broken);
      addTearDown(worker.close);
      for (var i = 0; i < 2; i++) {
        await expectLater(
          worker.run(_count, null, timeout: const Duration(seconds: 5)),
          throwsA(
            isA<HwException>().having(
              (e) => e.message,
              'message',
              contains('could not be opened'),
            ),
          ),
        );
      }
      expect(worker.started, 1);
    },
  );

  test('a closed worker starts again when it is asked', () async {
    final worker = HwWorker(_open);
    expect(await worker.run(_count, null), 1);
    worker.close();
    expect(await worker.run(_count, null), 1);
    expect(worker.started, 2);
    worker.close();
  });
}
