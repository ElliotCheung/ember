// What was tried and what came of it: kept for the report after the message
// has gone, on disk for the next run, and with nobody's name in it.
import 'dart:io';

import 'package:ember/hub.dart';
import 'package:ember/hw/cooling.dart';
import 'package:ember/hw/leds.dart';
import 'package:ember/hw/raw.dart';
import 'package:ember/hw/report.dart';
import 'package:ember/hw/sim.dart';
import 'package:ember/tries.dart';
import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  late Directory folder;
  late String path;
  setUp(() {
    folder = Directory.systemTemp.createTempSync('ember-tries');
    path = '${folder.path}\\last-run.txt';
  });
  tearDown(() {
    try {
      folder.deleteSync(recursive: true);
    } on FileSystemException {
      // Windows may still hold the folder for a moment.
    }
  });

  test(
    'every change is in the report, with the firmware\'s own words',
    () async {
      final backend = SimBackend();
      final hub = Hub(backend, clock: () => DateTime(2026, 12, 23, 14, 3, 5));
      addTearDown(hub.dispose);
      await hub.refresh();
      expect(await hub.report(), contains('Nothing was changed.'));

      expect(await hub.chooseFanMode(0), isNull);
      backend.fault = (task) => task == applyPowerProfile
          ? const HwException('The driver refused the request', 0x57)
          : null;
      final problem = await hub.choosePower('LOW POWER');
      backend.fault = null;
      expect(problem, contains('0x00000057'));
      await hub.changeLight(0, Indicator.powerState, {0: 40});

      final report = await hub.report();
      expect(
        report,
        contains('2026-12-23 14:03:05  Fan mode Quiet: done, and read back'),
      );
      expect(
        report,
        contains(
          'Processor power Low power: failed. '
          'The driver refused the request (0x00000057)',
        ),
      );
      expect(report, contains('Power button, Power state: brightness 40'));
      expect(report, contains('== Changes tried in the run before =='));
      expect(report, contains('None on record.'));
      expect(hub.tries.detailsOf(problem!), contains('0x00000057'));
      expect(hub.tries.detailsOf('something else'), isNull);
    },
  );

  test(
    'a preset the controller did not take is a failure on the list',
    () async {
      final backend = SimBackend();
      final hub = Hub(backend);
      addTearDown(hub.dispose);
      await hub.refresh();
      // The write is lost: the controller stays on the curve it had.
      final deaf = Hub(_Deaf(backend.hw));
      addTearDown(deaf.dispose);
      await deaf.refresh();
      expect(await deaf.chooseFanMode(2), contains('is not that one'));
      expect(deaf.tries.all.single.problem, contains('is not that one'));
    },
  );

  test('Ember letting go by itself is on the list too', () async {
    final backend = SimBackend();
    final hub = Hub(backend);
    addTearDown(hub.dispose);
    await hub.refresh();
    await hub.holdFans(40);
    backend.hw.gpuCelsius = 96;
    await hub.sample();
    await hub.sample();
    expect(hub.tries.all.map((one) => one.what), [
      'Hold the fans at 40 %',
      'Fans back to automatic, by Ember itself at 96 °C',
    ]);
  });

  test('letting go that fails at every reading is one entry', () async {
    final backend = SimBackend();
    final hub = Hub(backend);
    addTearDown(hub.dispose);
    await hub.refresh();
    await hub.holdFans(40);
    backend.hw.gpuCelsius = 96;
    backend.fault = (task) => task == releaseFanLevel
        ? const HwException('The driver refused the request')
        : null;
    for (var i = 0; i < 8; i++) {
      await hub.sample();
    }
    expect(hub.tries.all, hasLength(2));
    expect(hub.tries.all.last.problem, contains('refused'));
    backend.fault = null;
    await hub.sample();
    expect(hub.tries.all, hasLength(2));
    expect(hub.tries.all.last.outcome, 'done, and read back');
    expect(hub.cooling!.fixedSpeed, isFalse);
  });

  test(
    'a computer that does not answer the report still gives the list',
    () async {
      final backend = SimBackend();
      final hub = Hub(backend);
      addTearDown(hub.dispose);
      await hub.refresh();
      await hub.chooseFanMode(2);
      backend.fault = (task) =>
          task == buildReport ? const HwException('No answer') : null;
      final report = await hub.report();
      expect(report, contains('could not be read: No answer'));
      expect(report, contains('Fan mode Cool: done'));
    },
  );

  test('the file holds this run and the one before, and no more', () async {
    Future<Tries> run(String what, String? problem) async {
      final tries = Tries(path: path, version: '0.3.2');
      tries.end(tries.begin(what), problem);
      await tries.flush();
      return tries;
    }

    await run('first', 'The driver refused the request');
    expect(
      File(path).readAsStringSync(),
      contains('first: failed. The driver refused the request'),
    );
    final second = await run('second', null);
    expect(await second.readBefore(), contains('first'));
    final third = await run('third', null);
    final before = await third.readBefore();
    expect(before, contains('second'));
    expect(before, isNot(contains('first')));
    final text = File(path).readAsStringSync();
    expect(text.indexOf('third'), lessThan(text.indexOf('second')));
    expect(text, isNot(contains('first')));
    expect(folder.listSync(), hasLength(1), reason: 'nothing left beside it');

    // A run that changes nothing leaves the last list where it is.
    final idle = Tries(path: path, version: '0.3.2');
    expect(await idle.readBefore(), contains('third'));
    expect(File(path).readAsStringSync(), text);
  });

  test('a change that never came back is on disk as just that', () async {
    final tries = Tries(path: path);
    tries.begin('Hold the fans at 40 %');
    await tries.flush();
    expect(
      File(path).readAsStringSync(),
      contains('Hold the fans at 40 %: no answer yet'),
    );
  });

  test('no names, folders or addresses', () {
    const who = {'USERNAME': 'maria', 'COMPUTERNAME': 'STUDY-NUC'};
    String clean(String text) => withoutNames(text, environment: who);
    expect(
      clean(r"Failed to load 'C:\Users\maria\My apps\Ember\ember_hw.dll': 126"),
      "Failed to load 'ember_hw.dll': 126",
    );
    expect(
      clean('maria on STUDY-NUC, 192.168.1.20, 00:1a:2b:3c:4d:5e'),
      ('(name) on (name), (address), (address)'),
    );
    // The firmware's own words are left as they are.
    const words = 'The firmware refused the call (0x80041010)';
    expect(clean(words), words);
  });

  testWidgets('the message has the words to select, and the report has them '
      'after it has gone', (tester) async {
    final backend = SimBackend();
    await start(tester, backend: backend);
    backend.fault = (task) => task == setFanMode
        ? const HwException('The driver refused the request', 0x57)
        : null;
    await press(tester, 'fan-mode-0');
    await tester.tap(find.byKey(const ValueKey('confirm-cooling')));
    await tester.pumpAndSettle();
    expect(find.text('The fan mode did not change'), findsOneWidget);
    await tester.tap(find.text('Details'));
    await tester.pumpAndSettle();
    final details = tester
        .widgetList<SelectableText>(find.byType(SelectableText))
        .map((text) => text.data)
        .single!;
    expect(details, contains('Fan mode Quiet: failed.'));
    expect(details, contains('0x00000057'));

    backend.fault = null;
    await press(tester, 'fan-mode-2');
    expect(find.text('The fan mode did not change'), findsNothing);
    await go(tester, 'report');
    await tester.tap(find.byKey(const ValueKey('report-read')));
    await tester.pumpAndSettle();
    final report = tester
        .widget<SelectableText>(find.byKey(const ValueKey('report-text')))
        .data!;
    expect(report, contains('Fan mode Quiet: failed.'));
    expect(report, contains('Fan mode Cool: done'));
    await finish(tester);
  });
}

/// A controller that says yes to every fan table and keeps the one it had.
class _Deaf extends SimBackend {
  _Deaf(super.hw);
  @override
  Future<T> run<A, T>(
    T Function(RawHw hw, A argument) task,
    A argument, {
    Duration? timeout,
  }) async => task == setFanMode
      ? readCooling(hw, null) as T
      : super.run(task, argument, timeout: timeout);
}
