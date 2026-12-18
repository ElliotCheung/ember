import 'dart:async';

import 'package:flutter/foundation.dart';

import 'hw/cooling.dart';
import 'hw/leds.dart';
import 'hw/monitor.dart';
import 'hw/raw.dart';
import 'hw/report.dart';

/// The app's picture of the computer, and the only place that changes it.
///
/// Every request to the hardware goes through one queue, so a write never
/// overlaps a read, and every write is followed by reading the setting back:
/// what the screens show is what the computer says, never what was asked for.
/// Nothing is written when the app starts.
class Hub extends ChangeNotifier {
  final Backend backend;
  final String version;

  /// A copy that only watches, such as the desktop widget: it never writes,
  /// so it leaves the fan guard to the main window.
  final bool readOnly;
  Hub(this.backend, {this.version = '0.3.2', this.readOnly = false});

  LedState? leds;
  CoolingState? cooling;
  Reading reading = const Reading();

  /// Processor load over the last two minutes, oldest first.
  List<double> load = const [];

  /// A write or a full read is under way; controls wait for it.
  bool busy = false;

  /// Whether a fan or power change has been confirmed once in this run.
  bool confirmedCooling = false;

  /// Whether holding the fans at a level has been confirmed in this run.
  bool confirmedHold = false;

  /// Set when Ember itself let go of a held fan level because the NUC ran
  /// hot: the temperature it read and when. Cleared by the next hold or by
  /// the person.
  ({int celsius, DateTime at, String? problem})? guard;

  /// At or above this, twice in a row, a held fan level is let go.
  static const guardCelsius = 90;
  int _hot = 0;

  Future<void> _queue = Future.value();
  Timer? _timer;
  bool _watching = false, _disposed = false, _sampling = false;

  bool get demo => backend.demo;
  bool get elevated => cooling?.elevated ?? true;
  EcKind get _ec => cooling?.driverPresent == true && cooling!.elevated
      ? cooling!.ec
      : EcKind.unknown;

  Future<T> _run<A, T>(T Function(RawHw hw, A argument) task, A argument) {
    final done = _queue.then((_) => backend.run(task, argument));
    _queue = done.then<void>((_) {}, onError: (_) {});
    return done;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Reads everything. Safe to call at any time; it changes nothing.
  Future<void> refresh() async {
    busy = true;
    _notify();
    try {
      final c = await _run(readCooling, null);
      final l = await _run(readLeds, _coding);
      cooling = c;
      leds = l;
      _retime();
      await sample();
    } on Object catch (error) {
      leds ??= LedState(problem: _plain(error));
    } finally {
      busy = false;
      _notify();
    }
  }

  /// Takes one monitor reading.
  Future<void> sample() async {
    if (_sampling) return;
    _sampling = true;
    try {
      final next = await _run(readMonitor, _ec);
      reading = next;
      final cpu = next.cpuLoad;
      if (cpu != null) {
        load = [...load.skip(load.length >= 60 ? 1 : 0), cpu];
      }
      _notify();
      _sampling = false;
      await _guardFans(next);
    } on Object {
      // A missed reading is not worth a message; the next one follows.
    } finally {
      _sampling = false;
    }
  }

  /// While a fan level is held, nothing but Ember reacts to heat. So Ember
  /// keeps reading, and when the warmest temperature it can see stays at
  /// [guardCelsius] or above for two readings it hands the fans back to
  /// the firmware's curve.
  Future<void> _guardFans(Reading now) async {
    final state = cooling;
    if (readOnly || state == null || !state.fixedSpeed || busy) {
      _hot = 0;
      return;
    }
    final hottest = now.hottest;
    if (hottest == null || hottest < guardCelsius) {
      _hot = 0;
      return;
    }
    if (++_hot < 2) return;
    _hot = 0;
    final problem = await _write(() => _cooling(_run(releaseFanLevel, null)));
    guard = (celsius: hottest.round(), at: DateTime.now(), problem: problem);
    _notify();
  }

  void dismissGuard() {
    guard = null;
    _notify();
  }

  /// Polls while a page that shows live numbers is open.
  set watching(bool value) {
    if (value == _watching) return;
    _watching = value;
    _retime();
  }

  /// Readings run while a page shows them, and for as long as a fan level
  /// is held, whichever page is open.
  void _retime() {
    final want =
        !_disposed && (_watching || (!readOnly && cooling?.fixedSpeed == true));
    if (want && _timer == null) {
      unawaited(sample());
      _timer = Timer.periodic(const Duration(seconds: 2), (_) => sample());
    } else if (!want) {
      _timer?.cancel();
      _timer = null;
    }
  }

  Future<String?> _write(Future<void> Function() action) async {
    if (busy) return 'Ember is still finishing the last change';
    busy = true;
    _notify();
    try {
      await action();
      return null;
    } on Object catch (error) {
      return _plain(error);
    } finally {
      busy = false;
      _notify();
    }
  }

  /// How this firmware answers "what is this light showing", once a change
  /// or a read has shown it. A later read falls back on it when the lights'
  /// answers settle nothing by themselves.
  IndicatorCoding? get _coding {
    final now = leds;
    return now == null || now.zones.isEmpty ? null : now.coding;
  }

  void _replace(LedZone zone) {
    final now = leds;
    if (now == null) return;
    leds = LedState(
      link: now.link,
      version: now.version,
      coding: zone.coding,
      problem: now.problem,
      zones: [
        for (final z in now.zones)
          if (z.type == zone.type) zone else z,
      ],
    );
  }

  /// Each of these returns null when the computer confirmed the change, or
  /// a sentence saying what went wrong.
  Future<String?> chooseIndicator(int type, int indicator) => _write(
    () => _light(
      _run(setIndicator, (leds!.link, type, indicator, leds!.coding)),
    ),
  );

  Future<String?> changeLight(int type, int indicator, Map<int, int> values) =>
      _write(
        () => _light(
          _run(setItems, (leds!.link, type, indicator, values, leds!.coding)),
        ),
      );

  Future<String?> lightsOff() => _write(() async {
    try {
      leds = await _run(allOff, (leds!.link, _coding));
    } on Object {
      await _reread();
      rethrow;
    }
  });

  /// Takes the light a change read back. When the change failed, reads the
  /// lights again, so the page shows what the computer says and not what
  /// it showed before.
  Future<void> _light(Future<LedZone> change) async {
    try {
      final zone = await change;
      final changed = zone.coding != leds?.coding;
      _replace(zone);
      // The change showed that the firmware answers the other way from
      // what Ember had taken on trust: read the other lights that way too.
      if (changed) await _reread();
    } on Object {
      await _reread();
      rethrow;
    }
  }

  Future<void> _reread() async {
    try {
      leds = await _run(readLeds, _coding);
    } on Object {
      // Keep the last picture; the failure itself is what gets reported.
    }
  }

  Future<String?> keepLights() => _write(() async {
    await _run(_save, leds!.link);
  });

  Future<String?> chooseFanMode(int mode) =>
      _write(() => _cooling(_run(setFanMode, mode)));

  /// Holds every fan at [percent] until a mode is chosen or the level is
  /// let go.
  Future<String?> holdFans(int percent) => _write(() async {
    await _cooling(_run(setFanLevel, percent));
    guard = null;
  });

  /// Lets go of a held level; the fans follow the firmware's curve again.
  Future<String?> releaseFans() =>
      _write(() => _cooling(_run(releaseFanLevel, null)));

  Future<String?> choosePower(String name) =>
      _write(() => _cooling(_run(applyPowerProfile, name)));

  /// Takes the state a cooling change read back. When the change failed,
  /// reads the computer again so the page still shows what is true.
  Future<void> _cooling(Future<CoolingState> change) async {
    try {
      cooling = await change;
    } on Object {
      try {
        cooling = await _run(readCooling, null);
      } on Object {
        // Keep the last picture; the failure itself is what gets reported.
      }
      rethrow;
    } finally {
      _retime();
    }
  }

  /// The read-only hardware report, as text.
  Future<String> report() => _run(buildReport, version);

  /// Starts Ember again as administrator. True when Windows agreed, in
  /// which case this copy should close.
  bool restartElevated() {
    final started = backend.relaunchElevated(
      demo ? const ['--demo'] : const [],
    );
    if (demo) unawaited(refresh());
    return started;
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}

void _save(RawHw hw, LedLink link) => saveLeds(hw, link);

String _plain(Object error) =>
    error is HwException ? error.toString() : 'Something went wrong: $error';
