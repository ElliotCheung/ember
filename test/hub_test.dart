import 'dart:async';

import 'package:ember/hub.dart';
import 'package:ember/hw/cooling.dart';
import 'package:ember/hw/monitor.dart';
import 'package:ember/hw/raw.dart';
import 'package:ember/hw/sim.dart';
import 'package:flutter_test/flutter_test.dart';

const _short = Duration(milliseconds: 60);

/// A hub that gives every request a short time, so a hang is over quickly.
Hub _hub(SimBackend backend, {DateTime Function()? clock}) => Hub(
  backend,
  readTimeout: _short,
  writeTimeout: _short,
  sampleTimeout: _short,
  reportTimeout: _short,
  clock: clock,
);

/// A call that never comes back.
Future<void> _forever() => Completer<void>().future;

void main() {
  group('a call that hangs', () {
    test('is given up, says so, and leaves the controls free', () async {
      final backend = SimBackend();
      final hub = _hub(backend);
      addTearDown(hub.dispose);
      await hub.refresh();
      backend.stall = (task) => task == setFanMode ? _forever() : null;

      final problem = await hub.chooseFanMode(0);
      expect(problem, contains('did not answer'));
      expect(hub.busy, isFalse);
      expect(backend.hw.log, isEmpty, reason: 'nothing reached the fans');
      // What the page shows is what the computer still says.
      expect(hub.cooling!.activeMode, 1);

      // And the next change goes through.
      backend.stall = null;
      expect(await hub.chooseFanMode(0), isNull);
      expect(hub.cooling!.activeMode, 0);
    });

    test('at start leaves a page that says why, not one that waits', () async {
      final backend = SimBackend()
        ..stall = (task) => task == readCooling ? _forever() : null;
      final hub = _hub(backend);
      addTearDown(hub.dispose);
      await hub.refresh();
      expect(hub.busy, isFalse);
      expect(hub.cooling, isNull);
      expect(hub.coolingProblem, contains('did not answer'));
      // The lights were read all the same.
      expect(hub.leds!.zones, isNotEmpty);

      backend.stall = null;
      await hub.refresh();
      expect(hub.cooling, isNotNull);
      expect(hub.coolingProblem, isNull);
    });

    test('a read that throws anything at all ends the same way', () async {
      final backend = SimBackend()
        ..fault = (task) => task == readCooling ? StateError('odd') : null;
      final hub = _hub(backend);
      addTearDown(hub.dispose);
      await hub.refresh();
      expect(hub.busy, isFalse);
      expect(hub.coolingProblem, contains('Something went wrong'));
    });
  });

  group('the heat guard', () {
    test('lets go while a write is still under way', () async {
      final backend = SimBackend();
      final sim = backend.hw;
      final hub = _hub(backend);
      addTearDown(hub.dispose);
      await hub.refresh();
      expect(await hub.holdFans(40), isNull);
      await hub.sample();
      sim.gpuCelsius = 95;
      await hub.sample();
      expect(hub.guard, isNull, reason: 'one hot reading is not enough');

      // A change of power mode hangs in the driver.
      backend.stall = (task) => task == applyPowerProfile ? _forever() : null;
      final write = hub.choosePower('LOW POWER');
      await Future<void>.delayed(Duration.zero);
      expect(hub.busy, isTrue);

      // The reading takes its turn behind the write, which is given up at
      // its time; busy or not, the guard then acts.
      await hub.sample();
      expect(hub.guard, isNotNull);
      expect(hub.guard!.celsius, 95);
      expect(hub.guard!.problem, isNull);
      expect(hub.cooling!.fixedSpeed, isFalse);
      expect(readCooling(sim, null).fanLevel, isNull);
      expect(await write, contains('did not answer'));
      expect(hub.busy, isFalse);
    });

    test('is not put off by a write between two hot readings', () async {
      final backend = SimBackend();
      final hub = _hub(backend);
      addTearDown(hub.dispose);
      await hub.refresh();
      await hub.holdFans(40);
      await hub.sample();
      backend.hw.gpuCelsius = 95;
      await hub.sample();
      // A light is changed between the first hot reading and the second.
      final light = hub.lightsOff();
      await hub.sample();
      await light;
      expect(hub.guard?.celsius, 95);
      expect(hub.cooling!.fixedSpeed, isFalse);
    });

    test('lets go when it can no longer read the temperature', () async {
      final backend = SimBackend();
      final hub = _hub(backend);
      addTearDown(hub.dispose);
      await hub.refresh();
      expect(await hub.holdFans(40), isNull);
      await hub.sample();
      expect(hub.reading.hottest, isNotNull);

      // Readings stop arriving: every one hangs.
      backend.stall = (task) => task == readMonitor ? _forever() : null;
      for (var i = 0; i < Hub.blindReadings - 1; i++) {
        await hub.sample();
        expect(hub.guard, isNull);
        expect(hub.cooling!.fanLevel, 40);
      }
      await hub.sample();
      expect(hub.guard, isNotNull);
      expect(hub.guard!.blind, isTrue);
      expect(hub.guard!.celsius, isNull);
      expect(hub.guard!.problem, isNull);
      expect(hub.cooling!.fixedSpeed, isFalse);
      expect(readCooling(backend.hw, null).fanLevel, isNull);
    });

    test('a reading with no temperature in it counts as none', () async {
      final backend = SimBackend();
      final hub = _hub(backend);
      addTearDown(hub.dispose);
      await hub.refresh();
      await hub.holdFans(40);
      await hub.sample();
      backend.fault = (task) =>
          task == readMonitor ? const HwException('The driver refused') : null;
      for (var i = 0; i < Hub.blindReadings; i++) {
        await hub.sample();
      }
      expect(hub.guard?.blind, isTrue);
      expect(hub.cooling!.fixedSpeed, isFalse);
    });

    test('one missed reading between good ones lets go of nothing', () async {
      final backend = SimBackend();
      final hub = _hub(backend);
      addTearDown(hub.dispose);
      await hub.refresh();
      await hub.holdFans(40);
      for (var round = 0; round < 4; round++) {
        backend.fault = (task) =>
            task == readMonitor ? const HwException('busy') : null;
        await hub.sample();
        await hub.sample();
        backend.fault = null;
        await hub.sample();
      }
      expect(hub.guard, isNull);
      expect(hub.cooling!.fanLevel, 40);
    });

    test('does not let go of a level taken with no temperature to read: '
        'the person was told nothing watches', () async {
      final backend = SimBackend()
        ..fault = (task) =>
            task == readMonitor ? const HwException('no counters') : null;
      final hub = _hub(backend);
      addTearDown(hub.dispose);
      await hub.refresh();
      expect(hub.reading.hottest, isNull);
      expect(await hub.holdFans(40), isNull);
      for (var i = 0; i < 6; i++) {
        await hub.sample();
      }
      expect(hub.guard, isNull);
      expect(hub.cooling!.fanLevel, 40);

      // Once a temperature has been seen, losing it again does count.
      backend.fault = null;
      await hub.sample();
      backend.fault = (task) =>
          task == readMonitor ? const HwException('no counters') : null;
      for (var i = 0; i < Hub.blindReadings; i++) {
        await hub.sample();
      }
      expect(hub.guard?.blind, isTrue);
    });

    test('tries again when the fans could not be handed back', () async {
      final backend = SimBackend();
      final hub = _hub(backend);
      addTearDown(hub.dispose);
      await hub.refresh();
      await hub.holdFans(40);
      await hub.sample();
      backend.hw.gpuCelsius = 96;
      backend.fault = (task) => task == releaseFanLevel
          ? const HwException('The driver refused the request')
          : null;
      await hub.sample();
      await hub.sample();
      expect(hub.guard!.problem, contains('refused'));
      expect(hub.cooling!.fanLevel, 40, reason: 'still held, and shown so');

      backend.fault = null;
      await hub.sample();
      expect(hub.guard!.problem, isNull);
      expect(hub.guard!.celsius, 96);
      expect(hub.cooling!.fixedSpeed, isFalse);
    });
  });

  group('readings', () {
    test('a new reading tells the numbers, not the whole hub', () async {
      final hub = _hub(SimBackend());
      addTearDown(hub.dispose);
      await hub.refresh();
      var hubTold = 0, numbersTold = 0, loadTold = 0;
      hub.addListener(() => hubTold++);
      hub.readingNow.addListener(() => numbersTold++);
      hub.loadNow.addListener(() => loadTold++);
      for (var i = 0; i < 3; i++) {
        await hub.sample();
      }
      expect(numbersTold, 3);
      expect(loadTold, 3);
      expect(hubTold, 0);
      expect(hub.load, hasLength(4));
      expect(hub.reading.cpuLoad, isNotNull);
    });

    test('missed readings are counted in seconds, and forgotten when one '
        'arrives', () async {
      var now = DateTime(2026, 12, 22, 9);
      final backend = SimBackend();
      final hub = _hub(backend, clock: () => now);
      addTearDown(hub.dispose);
      await hub.refresh();
      final before = hub.reading;
      expect(hub.staleSeconds.value, isNull);
      expect(hub.lastReadAt, now);

      backend.stall = (task) => task == readMonitor ? _forever() : null;
      now = now.add(const Duration(seconds: 2));
      await hub.sample();
      expect(hub.staleSeconds.value, isNull, reason: 'one miss is a moment');
      now = now.add(const Duration(seconds: 2));
      await hub.sample();
      expect(hub.staleSeconds.value, 4);
      now = now.add(const Duration(seconds: 9));
      await hub.sample();
      expect(hub.staleSeconds.value, 13);
      // The old numbers stay on show.
      expect(hub.reading, same(before));

      backend.stall = null;
      await hub.sample();
      expect(hub.staleSeconds.value, isNull);
      expect(hub.reading, isNot(same(before)));
    });

    test('every round trip is timed, and the report says how long', () async {
      final backend = SimBackend();
      final hub = _hub(backend);
      addTearDown(hub.dispose);
      final heard = <String>[];
      hub.timings.addListener(() => heard.add(hub.timings.last!.what));
      await hub.refresh();
      await hub.sample();
      await hub.chooseFanMode(2);
      backend.stall = (task) => task == setFanMode ? _forever() : null;
      await hub.chooseFanMode(0);
      backend.stall = null;

      expect(
        heard,
        containsAll(['read fans and power', 'reading', 'fan mode']),
      );
      expect(hub.timings.of('reading')!.count, 2);
      final mode = hub.timings.of('fan mode')!;
      expect(mode.count, 2);
      expect(mode.failed, 1);
      expect(mode.longest, greaterThanOrEqualTo(_short));

      final report = await hub.report();
      expect(report, contains('hardware report'));
      expect(report, contains('How long this computer took to answer'));
      expect(report, contains('fan mode: 2 times'));
      expect(report, contains('1 without an answer'));
    });
  });
}
