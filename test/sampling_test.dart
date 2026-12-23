// Readings stop while nobody can see them, start again at once, and never
// stop while a fan level is held.
import 'package:ember/app_settings.dart';
import 'package:ember/hw/cooling.dart';
import 'package:ember/hw/monitor.dart';
import 'package:ember/hw/raw.dart';
import 'package:ember/hw/sim.dart';
import 'package:ember/ui/desk_widget.dart';
import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

class _Counting extends SimBackend {
  int readings = 0, calls = 0;
  @override
  Future<T> run<A, T>(
    T Function(RawHw hw, A argument) task,
    A argument, {
    Duration? timeout,
  }) {
    calls++;
    if (task == readMonitor) readings++;
    return super.run(task, argument, timeout: timeout);
  }
}

void _lifecycle(WidgetTester tester, List<AppLifecycleState> states) {
  for (final state in states) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
}

const _minimise = [AppLifecycleState.inactive, AppLifecycleState.hidden];
const _restore = [AppLifecycleState.inactive, AppLifecycleState.resumed];

/// The ways a window goes out of sight, and back.
final _ways =
    <
      String,
      (
        Future<void> Function(WidgetTester, PretendRunner),
        Future<void> Function(WidgetTester, PretendRunner),
      )
    >{
      'minimised': (
        (tester, _) async => _lifecycle(tester, _minimise),
        (tester, _) async => _lifecycle(tester, _restore),
      ),
      'in a disconnected session': (
        (_, runner) => runner.tell('session', false),
        (_, runner) => runner.tell('session', true),
      ),
    };

/// Time passes. A hidden window draws no frames, so the clock is moved in
/// steps, as the timers would see it.
Future<void> _wait(WidgetTester tester, int seconds) async {
  for (var i = 0; i < seconds; i++) {
    await tester.binding.delayed(const Duration(seconds: 1));
  }
}

void main() {
  for (final MapEntry(key: name, value: (leave, back)) in _ways.entries) {
    testWidgets('the window takes no readings while it is $name', (
      tester,
    ) async {
      final runner = PretendRunner(tester);
      final backend = _Counting();
      await start(tester, backend: backend);
      await leave(tester, runner);
      await tester.binding.delayed(const Duration(milliseconds: 100));
      final before = backend.calls;
      await _wait(tester, 60);
      expect(backend.calls, before);

      // Seen again: a reading at once, not at the next two seconds.
      await back(tester, runner);
      await tester.pump();
      expect(backend.readings, greaterThan(0));
      expect(backend.calls, before + 1);
      await _wait(tester, 6);
      expect(backend.calls, before + 4);
      await finish(tester);
    });

    testWidgets('the widget takes no readings while it is $name', (
      tester,
    ) async {
      final runner = PretendRunner(tester);
      final backend = _Counting();
      await tester.pumpWidget(
        DeskWidgetApp(settings: AppSettings.memory(), backend: backend),
      );
      await tester.pump(const Duration(seconds: 3));
      await leave(tester, runner);
      await tester.binding.delayed(const Duration(milliseconds: 100));
      final before = backend.calls;
      await _wait(tester, 60);
      expect(backend.calls, before);
      await back(tester, runner);
      await tester.pump();
      expect(backend.calls, greaterThan(before));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('a held level is still let go of in the heat while the window '
        'is $name', (tester) async {
      final runner = PretendRunner(tester);
      final backend = _Counting();
      await start(tester, backend: backend);
      await hold(tester);
      await leave(tester, runner);
      final before = backend.readings;
      await _wait(tester, 20);
      expect(backend.readings, before + 10, reason: 'it goes on watching');
      expect(readCooling(backend.hw, null).fanLevel, 60);

      backend.hw.gpuCelsius = 95;
      await _wait(tester, 6);
      expect(readCooling(backend.hw, null).fixedSpeed, isFalse);

      // Nothing is held now, and nobody looks: the readings stop.
      final after = backend.calls;
      await _wait(tester, 20);
      expect(backend.calls, after);

      await back(tester, runner);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('fan-guard')), findsOneWidget);
      await finish(tester);
    });

    testWidgets('a held level is let go of when the temperature is lost while '
        'the window is $name', (tester) async {
      final runner = PretendRunner(tester);
      final backend = _Counting();
      await start(tester, backend: backend);
      await hold(tester);
      await leave(tester, runner);
      await _wait(tester, 4);
      backend.fault = (task) =>
          task == readMonitor ? const HwException('no counters') : null;
      await _wait(tester, 10);
      expect(readCooling(backend.hw, null).fixedSpeed, isFalse);
      await back(tester, runner);
      backend.fault = null;
      await finish(tester);
    });
  }

  testWidgets('minimised and disconnected: both have to end', (tester) async {
    final runner = PretendRunner(tester);
    final backend = _Counting();
    await start(tester, backend: backend);
    _lifecycle(tester, _minimise);
    await runner.tell('session', false);
    await tester.binding.delayed(const Duration(milliseconds: 100));
    final before = backend.calls;
    await runner.tell('session', true);
    await _wait(tester, 10);
    expect(backend.calls, before);
    _lifecycle(tester, _restore);
    await tester.pump();
    expect(backend.calls, greaterThan(before));
    await finish(tester);
  });

  testWidgets('started in a session nobody is connected to, it reads once '
      'and waits', (tester) async {
    PretendRunner(tester, connected: false);
    final backend = _Counting();
    await start(tester, backend: backend);
    final before = backend.calls;
    await _wait(tester, 30);
    expect(backend.calls, before);
    await finish(tester);
  });
}
