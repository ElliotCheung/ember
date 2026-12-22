import 'dart:async';

import 'package:flutter/foundation.dart';

import 'hw/cooling.dart';
import 'hw/leds.dart';
import 'hw/monitor.dart';
import 'hw/raw.dart';
import 'hw/report.dart';
import 'hw/timings.dart';

/// Ember itself let go of a held fan level: why, and when.
class GuardEvent {
  /// The temperature it read; null when it let go because it could no
  /// longer read one.
  final int? celsius;
  final DateTime at;

  /// Why the fans could not be handed back, when they could not.
  final String? problem;
  const GuardEvent({this.celsius, required this.at, this.problem});

  /// Whether Ember let go because it could not see the temperature.
  bool get blind => celsius == null;
}

/// The app's picture of the computer, and the only place that changes it.
///
/// Every request to the hardware goes through one queue, so a write never
/// overlaps a read, and every write is followed by reading the setting back:
/// what the screens show is what the computer says, never what was asked for.
/// Nothing is written when the app starts.
///
/// Every request has a time to answer in. One that does not is given up, so
/// a firmware or driver call that hangs cannot leave the window waiting or
/// its controls switched off for good.
///
/// Two things change at different rates, and are listened to apart. The hub
/// itself notifies when the settings change (lights, fans, power, [busy],
/// [guard]). The monitor's numbers, which change every two seconds, are in
/// [readingNow], [loadNow] and [staleSeconds], so a new reading builds the
/// numbers again and not the page around them.
class Hub extends ChangeNotifier {
  final Backend backend;
  final String version;

  /// A copy that only watches, such as the desktop widget: it never writes,
  /// so it leaves the fan guard to the main window.
  final bool readOnly;

  /// How long each kind of request may take before it is given up.
  final Duration readTimeout, writeTimeout, sampleTimeout, reportTimeout;

  final DateTime Function() _clock;

  Hub(
    this.backend, {
    this.version = '0.3.2',
    this.readOnly = false,
    this.readTimeout = const Duration(seconds: 15),
    this.writeTimeout = const Duration(seconds: 20),
    this.sampleTimeout = const Duration(seconds: 8),
    this.reportTimeout = const Duration(seconds: 60),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  LedState? leds;
  CoolingState? cooling;

  /// Why fans and power could not be read the last time Ember tried; null
  /// when they could.
  String? coolingProblem;

  /// The monitor's last reading.
  final readingNow = ValueNotifier<Reading>(const Reading());

  /// Processor load over the last two minutes, oldest first.
  final loadNow = ValueNotifier<List<double>>(const []);

  /// How old [readingNow] is, in seconds, while readings are being missed;
  /// null while they arrive as they should.
  final staleSeconds = ValueNotifier<int?>(null);

  /// How long each kind of request has taken in this run.
  final timings = Timings();

  Reading get reading => readingNow.value;
  List<double> get load => loadNow.value;

  /// When the last reading arrived.
  DateTime? lastReadAt;
  DateTime? _firstAskedAt;
  int _missed = 0;

  /// A write or a full read is under way; controls wait for it.
  bool busy = false;

  /// Whether a fan or power change has been confirmed once in this run.
  bool confirmedCooling = false;

  /// Whether holding the fans at a level has been confirmed in this run.
  bool confirmedHold = false;

  /// Set when Ember itself let go of a held fan level, because the NUC ran
  /// hot or because Ember could no longer read how hot it was. Cleared by
  /// the next hold or by the person.
  GuardEvent? guard;

  /// At or above this, twice in a row, a held fan level is let go.
  static const guardCelsius = 90;

  /// After this many readings in a row with no temperature in them, a held
  /// fan level is let go: Ember does not hold fans it cannot watch.
  static const blindReadings = 3;

  int _hot = 0, _blind = 0;

  /// Whether a temperature could be read when the level was taken, or
  /// since. If not, the person was told that nothing watches, and agreed.
  bool _watched = false;
  bool _lettingGo = false;

  Future<void> _queue = Future.value();
  Timer? _timer;
  bool _watching = false, _disposed = false, _sampling = false;

  bool get demo => backend.demo;
  bool get elevated => cooling?.elevated ?? true;
  EcKind get _ec => cooling?.driverPresent == true && cooling!.elevated
      ? cooling!.ec
      : EcKind.unknown;

  /// Asks the computer for one thing, after whatever was asked before it,
  /// and gives it [timeout] from the moment it is its turn.
  Future<T> _run<A, T>(
    String what,
    T Function(RawHw hw, A argument) task,
    A argument,
    Duration timeout,
  ) {
    final asked = Stopwatch()..start();
    var waited = Duration.zero;
    final done = _queue.then((_) {
      waited = asked.elapsed;
      return backend.run(task, argument, timeout: timeout);
    });
    _queue = done.then<void>((_) {}, onError: (_) {});
    return done.then(
      (answer) {
        _timed(what, asked.elapsed - waited, waited, true);
        return answer;
      },
      onError: (Object error, StackTrace trace) {
        _timed(what, asked.elapsed - waited, waited, false);
        Error.throwWithStackTrace(error, trace);
      },
    );
  }

  void _timed(String what, Duration took, Duration waited, bool ok) {
    // An answer can arrive after the window that asked has closed.
    if (!_disposed) timings.add(what, took, waited: waited, ok: ok);
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Reads everything. Safe to call at any time; it changes nothing.
  Future<void> refresh() async {
    busy = true;
    _notify();
    try {
      // Each on its own: lights that cannot be read do not hide the fans.
      try {
        cooling = await _run(
          'read fans and power',
          readCooling,
          null,
          readTimeout,
        );
        coolingProblem = null;
      } on Object catch (error) {
        coolingProblem = _plain(error);
      }
      try {
        leds = await _run('read lights', readLeds, _coding, readTimeout);
      } on Object catch (error) {
        leds ??= LedState(problem: _plain(error));
      }
      _retime();
      await sample();
    } finally {
      busy = false;
      _notify();
    }
  }

  /// Takes one monitor reading. One that does not arrive is not worth a
  /// message; [staleSeconds] says how old the numbers are, and the next
  /// reading follows.
  Future<void> sample() async {
    if (_sampling || _disposed) return;
    _sampling = true;
    _firstAskedAt ??= _clock();
    Reading? next;
    try {
      next = await _run('reading', readMonitor, _ec, sampleTimeout);
    } on Object {
      next = null;
    } finally {
      _sampling = false;
    }
    if (_disposed) return;
    if (next == null || next.empty) {
      _missed++;
      // One missed reading can be a busy moment; two is worth saying.
      if (_missed >= 2) {
        final since = lastReadAt ?? _firstAskedAt!;
        staleSeconds.value = _clock().difference(since).inSeconds;
      }
    } else {
      _missed = 0;
      lastReadAt = _clock();
      staleSeconds.value = null;
      readingNow.value = next;
      final cpu = next.cpuLoad;
      if (cpu != null) {
        final load = loadNow.value;
        loadNow.value = [...load.skip(load.length >= 60 ? 1 : 0), cpu];
      }
    }
    await _guardFans(next);
  }

  /// While a fan level is held, nothing but Ember reacts to heat. So Ember
  /// keeps reading, whatever else it is doing, and hands the fans back to
  /// the firmware's curve in two cases: the warmest temperature it can see
  /// stays at [guardCelsius] or above for two readings, or it could see a
  /// temperature before and now cannot for [blindReadings] in a row (the
  /// driver stopped answering, a call hangs). It does not wait for a write
  /// that is under way to be let through: it takes its turn in the queue
  /// after it, and that write has its own time limit.
  Future<void> _guardFans(Reading? now) async {
    final state = cooling;
    if (readOnly || state == null || !state.fixedSpeed) {
      _hot = _blind = 0;
      _watched = false;
      return;
    }
    if (_lettingGo) return;
    final hottest = now?.hottest;
    if (hottest != null) {
      _watched = true;
      _blind = 0;
      if (hottest < guardCelsius) {
        _hot = 0;
        return;
      }
      if (++_hot < 2) return;
      await _letGo(hottest.round());
      return;
    }
    _hot = 0;
    // Never could see a temperature: the person was told so when they took
    // the level, and that nothing would go back to automatic for them.
    if (!_watched) return;
    if (++_blind < blindReadings) return;
    await _letGo(null);
  }

  /// Hands the fans back to the firmware. When that fails it is tried again
  /// at the next reading, for as long as the level is held.
  Future<void> _letGo(int? celsius) async {
    _lettingGo = true;
    String? problem;
    try {
      cooling = await _run(
        'let go of fans',
        releaseFanLevel,
        null,
        writeTimeout,
      );
    } on Object catch (error) {
      problem = _plain(error);
      try {
        cooling = await _run(
          'read fans and power',
          readCooling,
          null,
          readTimeout,
        );
      } on Object {
        // Keep the last picture; the failure itself is what gets reported.
      }
    } finally {
      _lettingGo = false;
    }
    if (_disposed) return;
    if (problem == null) _hot = _blind = 0;
    guard = GuardEvent(celsius: celsius, at: _clock(), problem: problem);
    _retime();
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
      _run('change a light', setIndicator, (
        leds!.link,
        type,
        indicator,
        leds!.coding,
      ), writeTimeout),
    ),
  );

  Future<String?> changeLight(int type, int indicator, Map<int, int> values) =>
      _write(
        () => _light(
          _run('change a light', setItems, (
            leds!.link,
            type,
            indicator,
            values,
            leds!.coding,
          ), writeTimeout),
        ),
      );

  Future<String?> lightsOff() => _write(() async {
    try {
      leds = await _run('lights off', allOff, (
        leds!.link,
        _coding,
      ), writeTimeout);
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
      leds = await _run('read lights', readLeds, _coding, readTimeout);
    } on Object {
      // Keep the last picture; the failure itself is what gets reported.
    }
  }

  Future<String?> keepLights() => _write(() async {
    await _run('keep lights', _save, leds!.link, writeTimeout);
  });

  Future<String?> chooseFanMode(int mode) =>
      _write(() => _cooling(_run('fan mode', setFanMode, mode, writeTimeout)));

  /// Holds every fan at [percent] until a mode is chosen or the level is
  /// let go.
  Future<String?> holdFans(int percent) => _write(() async {
    // Whether anything can watch the temperature while the level is held.
    final watched = reading.hottest != null;
    await _cooling(_run('hold fans', setFanLevel, percent, writeTimeout));
    _watched = watched;
    _hot = _blind = 0;
    guard = null;
  });

  /// Lets go of a held level; the fans follow the firmware's curve again.
  Future<String?> releaseFans() => _write(
    () => _cooling(_run('let go of fans', releaseFanLevel, null, writeTimeout)),
  );

  Future<String?> choosePower(String name) => _write(
    () => _cooling(
      _run('processor power', applyPowerProfile, name, writeTimeout),
    ),
  );

  /// Takes the state a cooling change read back. When the change failed,
  /// reads the computer again so the page still shows what is true.
  Future<void> _cooling(Future<CoolingState> change) async {
    try {
      cooling = await change;
      coolingProblem = null;
    } on Object {
      try {
        cooling = await _run(
          'read fans and power',
          readCooling,
          null,
          readTimeout,
        );
      } on Object {
        // Keep the last picture; the failure itself is what gets reported.
      }
      rethrow;
    } finally {
      _retime();
    }
  }

  /// The read-only hardware report, as text, with how long this computer
  /// has taken to answer Ember in this run under it.
  Future<String> report() async {
    final text = await _run(
      'hardware report',
      buildReport,
      version,
      reportTimeout,
    );
    return '${text.trimRight()}\n\n'
        '== How long this computer took to answer ==\n'
        '${timings.describe()}\n';
  }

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
    readingNow.dispose();
    loadNow.dispose();
    staleSeconds.dispose();
    timings.dispose();
    super.dispose();
  }
}

void _save(RawHw hw, LedLink link) => saveLeds(hw, link);

String _plain(Object error) =>
    error is HwException ? error.toString() : 'Something went wrong: $error';
