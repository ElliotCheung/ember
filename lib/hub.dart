import 'dart:async';

import 'package:flutter/foundation.dart';

import 'app_settings.dart';
import 'hw/cooling.dart';
import 'hw/leds.dart';
import 'hw/monitor.dart';
import 'hw/raw.dart';
import 'hw/report.dart';
import 'hw/timings.dart';
import 'tries.dart';
import 'version.dart';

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

/// What was last chosen in Ember and is not what the computer is on now,
/// as after a restart. Nothing puts it back but the person.
class LastChoice {
  /// What can be put back: the firmware lists it as it did then.
  final FanChoice? fan;
  final PowerChoice? power;

  /// What cannot, because the firmware lists it differently now, or not at
  /// all.
  final List<String> gone;
  const LastChoice({this.fan, this.power, this.gone = const []});

  bool get possible => fan != null || power != null;

  /// What the button puts back: "Quiet fans and Low power".
  String get names => [
    if (fan != null) '${fan!.label} fans',
    if (power != null) power!.phrase,
  ].join(' and ');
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
///
/// Readings are taken while somebody can see them ([watching] and [seen]),
/// and always while a fan level is held.
class Hub extends ChangeNotifier {
  final Backend backend;

  /// A copy that only watches, such as the desktop widget: it never writes,
  /// so it leaves the fan guard to the main window.
  final bool readOnly;

  /// How long each kind of request may take before it is given up.
  final Duration readTimeout, writeTimeout, sampleTimeout, reportTimeout;

  final DateTime Function() _clock;

  /// Where the fan mode and power preset last chosen are kept; null when
  /// they are not.
  final AppSettings? choices;

  /// Every change tried in this run and what came of it.
  final Tries tries;

  /// [triesPath] is the file the list of changes is kept in, if any.
  Hub(
    this.backend, {
    this.readOnly = false,
    this.choices,
    String? triesPath,
    this.readTimeout = const Duration(seconds: 15),
    this.writeTimeout = const Duration(seconds: 20),
    this.sampleTimeout = const Duration(seconds: 8),
    this.reportTimeout = const Duration(seconds: 60),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now,
       tries = Tries(path: triesPath, clock: clock);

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
  Timer? _timer, _soon;
  bool _watching = false, _seen = true;
  bool _disposed = false, _sampling = false;

  /// When a reading was last asked for, and whether the next one follows a
  /// pause: its processor load is then the average over the whole pause.
  DateTime? _askedAt;
  bool _afterPause = false;

  /// A level is being taken just now.
  bool _holding = false;

  bool get demo => backend.demo;
  bool get elevated => cooling?.elevated ?? true;

  /// Whether the fans are held at a level, by whichever run of Ember, and
  /// this window is what watches the temperature meanwhile.
  bool get fansHeld => !readOnly && cooling?.fixedSpeed == true;

  /// [fansHeld], or a level is being taken at this moment: the window
  /// should not close without a word.
  bool get mindsFans => fansHeld || (!readOnly && _holding);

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
        timings.add(what, asked.elapsed - waited, waited: waited, ok: true);
        return answer;
      },
      onError: (Object error, StackTrace trace) {
        timings.add(what, asked.elapsed - waited, waited: waited, ok: false);
        Error.throwWithStackTrace(error, trace);
      },
    );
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
    _askedAt = _clock();
    final afterPause = _afterPause;
    _afterPause = false;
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
      if (cpu != null && !afterPause) {
        final load = loadNow.value;
        loadNow.value = [...load.skip(load.length >= 60 ? 1 : 0), cpu];
      }
    }
    await _guardFans(next);
    if (readOnly) await _follow();
  }

  int _followed = 0;

  /// The window that only reads looks at the fan table again at every fifth
  /// reading: the mode and the level are set by another one.
  Future<void> _follow() async {
    final state = cooling;
    if (state == null || state.table == null || _followed++ % 5 != 4) return;
    try {
      final next = await _run(
        'read fan table',
        rereadFanTable,
        state,
        sampleTimeout,
      );
      if (_disposed || !identical(cooling, state)) return;
      cooling = next;
      if (next.activeMode != state.activeMode ||
          next.fixedSpeed != state.fixedSpeed ||
          next.fanLevel != state.fanLevel) {
        _notify();
      }
    } on Object {
      // The next look follows; the readings say when they are old.
    }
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

  /// The entry for letting go in the list of changes.
  Try? _guardTry;

  /// Hands the fans back to the firmware. When that fails it is tried again
  /// at the next reading, for as long as the level is held.
  Future<void> _letGo(int? celsius) async {
    _lettingGo = true;
    String? problem;
    // Tried again at every reading for as long as it fails: one entry.
    final again = guard?.problem == null ? null : _guardTry;
    final one = _guardTry =
        again ??
        tries.begin(
          celsius == null
              ? 'Fans back to automatic, by Ember itself: no temperature to read'
              : 'Fans back to automatic, by Ember itself at $celsius °C',
        );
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
      tries.end(one, problem);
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

  /// Whether anybody can see the window: false while it is minimised or the
  /// Remote Desktop session it is in is disconnected. Readings stop then,
  /// and start again at once when it can be seen, unless a fan level is
  /// held: watching the heat does not depend on being watched.
  bool get seen => _seen;
  set seen(bool value) {
    if (value == _seen) return;
    _seen = value;
    _retime();
  }

  /// A pause longer than this leaves a hole in the load's last two minutes.
  static const _pause = Duration(seconds: 10);

  /// Readings run while a page shows them to somebody, and for as long as a
  /// fan level is held, whichever page is open and whoever can see it.
  void _retime() {
    final want = !_disposed && ((_watching && _seen) || fansHeld);
    if (want && _timer == null) {
      final last = _askedAt;
      if (last != null && _clock().difference(last) > _pause) {
        loadNow.value = const [];
        _afterPause = true;
        // The load is counted between two readings: take the second soon.
        _soon = Timer(const Duration(milliseconds: 500), sample);
      }
      unawaited(sample());
      _timer = Timer.periodic(const Duration(seconds: 2), (_) => sample());
    } else if (!want) {
      _timer?.cancel();
      _soon?.cancel();
      _timer = _soon = null;
    }
  }

  /// Runs one change the person asked for, and notes it in [tries] as
  /// [what] with what came of it.
  Future<String?> _write(String what, Future<void> Function() action) async {
    if (busy) return 'Ember is still finishing the last change';
    busy = true;
    final one = tries.begin(what);
    _notify();
    try {
      await action();
      tries.end(one, null);
      return null;
    } on Object catch (error) {
      final problem = _plain(error);
      tries.end(one, problem);
      return problem;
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
  /// a sentence saying what went wrong. A light is changed as the page last
  /// showed it.
  Future<String?> chooseIndicator(LedZone zone, int indicator) => _write(
    '${zone.name}: show ${Indicator.name(indicator)}',
    () => _lights(
      _run('change a light', setIndicator, (
        leds!.link,
        zone,
        indicator,
      ), writeTimeout).then((zone) => [zone]),
    ),
  );

  Future<String?> changeLight(LedZone zone, Map<int, int> values) => _write(
    '${zone.name}, ${Indicator.name(zone.indicator!)}: '
    '${_settings(zone, values)}',
    () => _lights(
      _run('change a light', setItems, (
        leds!.link,
        zone,
        values,
      ), writeTimeout).then((zone) => [zone]),
    ),
  );

  /// What [values] of a light are, for the list of changes: "brightness 40".
  static String _settings(LedZone zone, Map<int, int> values) => [
    for (final MapEntry(:key, :value) in values.entries)
      switch (zone.items.where((item) => item.index == key).firstOrNull) {
        null => 'setting $key = $value',
        final item =>
          '${item.kind.name} $value'
              '${item.group.isEmpty ? '' : ' (${item.group.toLowerCase()})'}',
      },
  ].join(', ');

  /// What each light showed when Ember turned them all off in this run.
  final _shown = <int, int>{};

  /// Whether every light is off.
  bool get lightsAreOff =>
      leds?.zones.every((zone) => zone.indicator == Indicator.off) ?? false;

  /// Whether Ember turned the lights off and can have them back as they were.
  bool get canRelight => lightsAreOff && _shown.isNotEmpty;

  Future<String?> lightsOff() => _write('All lights off', () {
    final lit = [
      for (final zone in leds!.zones)
        if (zone.indicator != Indicator.off) zone,
    ];
    for (final zone in lit) {
      if (zone.indicator case final shown?) _shown[zone.type] = shown;
    }
    return _lights(
      _run('lights off', setIndicators, (
        leds!.link,
        [for (final zone in lit) (zone, Indicator.off)],
      ), writeTimeout),
    );
  });

  /// Has each light show again what it did before [lightsOff].
  Future<String?> relight() => _write('Lights back on', () async {
    await _lights(
      _run('lights back on', setIndicators, (
        leds!.link,
        [
          for (final zone in leds!.zones)
            if (_shown[zone.type] case final shown?) (zone, shown),
        ],
      ), writeTimeout),
    );
    _shown.clear();
  });

  /// Takes the lights a change read back. When the change failed, reads all
  /// of them again, so the page shows what the computer says and not what
  /// it showed before.
  Future<void> _lights(Future<List<LedZone>> change) async {
    final known = leds?.coding;
    try {
      (await change).forEach(_replace);
      // The change showed that the firmware answers the other way from
      // what Ember had taken on trust: read the other lights that way too.
      if (leds?.coding != known) await _reread();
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

  Future<String?> keepLights() => _write('Keep the lights', () async {
    await _run('keep lights', saveLeds, leds!.link, writeTimeout);
  });

  Future<String?> chooseFanMode(int mode) => _write(
    'Fan mode ${fanModeName(mode)}',
    () => _fanMode(mode, _run('fan mode', setFanMode, mode, writeTimeout)),
  );

  /// Takes the state a change to [mode] read back, and keeps the mode as the
  /// last one chosen when the controller really is on it.
  Future<void> _fanMode(int mode, Future<CoolingState> change) async {
    await _cooling(change);
    final running = FanChoice.running(cooling!);
    // Two modes can share one curve; the curve is what counts.
    if (running == null ||
        !FanChoice(mode, running.preset).listedBy(cooling!)) {
      throw const HwException(
        'Ember sent the preset, but the curve it read back is not that one. '
        'Nothing else was changed',
      );
    }
    choices?.fanChoice = FanChoice(mode, running.preset);
  }

  /// Holds every fan at [percent] until a mode is chosen or the level is
  /// let go. A held level is never kept for later.
  Future<String?> holdFans(int percent) async {
    _holding = true;
    try {
      return await _write('Hold the fans at $percent%', () async {
        // Whether anything can watch the temperature while the level is
        // held.
        final watched = reading.hottest != null;
        await _cooling(_run('hold fans', setFanLevel, percent, writeTimeout));
        _watched = watched;
        _hot = _blind = 0;
        guard = null;
      });
    } finally {
      _holding = false;
      _notify();
    }
  }

  /// Lets go of a held level; the fans follow the firmware's curve again.
  Future<String?> releaseFans() => _write(
    'Fans back to automatic',
    () => _cooling(_run('let go of fans', releaseFanLevel, null, writeTimeout)),
  );

  /// Lets go of a held level because Windows is ending the session. It does
  /// not ask, and does not wait for the person's last change to be shown:
  /// there are a few seconds, and after them nothing watches the fans.
  Future<void> releaseForEnd() async {
    if (!mindsFans) return;
    final one = tries.begin(
      'Fans back to automatic, by Ember itself: Windows is ending the session',
    );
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
    }
    tries.end(one, problem);
    _retime();
    _notify();
    await tries.flush();
  }

  /// Completes when no change or full read is under way.
  Future<void> settled() {
    if (!busy) return Future.value();
    final done = Completer<void>();
    void look() {
      if (busy) return;
      removeListener(look);
      done.complete();
    }

    addListener(look);
    return done.future;
  }

  Future<String?> choosePower(String name) =>
      _write('Processor power ${_powerLabel(name)}', () async {
        await _cooling(
          _run('processor power', applyPowerProfile, name, writeTimeout),
        );
        choices?.powerChoice = PowerChoice.running(cooling!);
      });

  static String _powerLabel(String name) =>
      PowerProfile(name, 0, 0, 0, false).label;

  /// What was last chosen in Ember, where the computer is on something else
  /// now; null when it is on just that, when nothing was chosen, or when
  /// Ember could not change it anyway. A held level is the person's own
  /// doing, so the fan mode is left out while there is one.
  LastChoice? get lastChoice {
    final state = cooling, kept = choices;
    if (readOnly || state == null || kept == null) return null;
    var fan = kept.fanChoice;
    if (fan != null &&
        (state.fanBlock != null ||
            state.table == null ||
            state.fixedSpeed ||
            FanChoice.running(state)?.preset == fan.preset)) {
      fan = null;
    }
    var power = kept.powerChoice;
    if (power != null &&
        (state.powerBlock != null || power.same(state.activeProfile))) {
      power = null;
    }
    if (fan == null && power == null) return null;
    final fanListed = fan == null || fan.listedBy(state);
    final powerListed = power == null || power.listedBy(state);
    return LastChoice(
      fan: fanListed ? fan : null,
      power: powerListed ? power : null,
      gone: [
        if (!fanListed) '${fan.label} fans',
        if (!powerListed) power.phrase,
      ],
    );
  }

  /// Puts [lastChoice] back, because the person asked for it. Each part is
  /// checked against the firmware's list again just before it is sent.
  Future<String?> putLastChoiceBack() async {
    final last = lastChoice;
    if (last == null || !last.possible) return null;
    final fan = last.fan, power = last.power;
    // One read more than a change made on the page.
    final time = writeTimeout + readTimeout;
    return _write('Put back ${last.names}', () async {
      if (fan != null) {
        await _fanMode(fan.mode, _run('fan mode', putFanModeBack, fan, time));
      }
      if (power != null) {
        await _cooling(_run('processor power', putPowerBack, power, time));
      }
    });
  }

  /// Forgets what was last chosen; the computer stays as it is.
  void forgetLastChoice() {
    choices
      ?..fanChoice = null
      ..powerChoice = null;
    _notify();
  }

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

  /// The read-only hardware report, as text. Under it: the changes tried in
  /// this run and in the one before with what came of each, and how long
  /// this computer has taken to answer. Those are there even when the
  /// computer does not answer the report itself.
  Future<String> report() async {
    String text;
    try {
      text = await _run(
        'hardware report',
        buildReport,
        appVersion,
        reportTimeout,
      );
    } on Object catch (error) {
      text =
          'Ember $appVersion hardware report\n'
          'The computer could not be read: ${withoutNames(_plain(error))}';
    }
    final before = await tries.readBefore();
    return '${text.trimRight()}\n\n'
        '== Changes tried in this run ==\n'
        '${tries.describe()}\n\n'
        '== Changes tried in the run before ==\n'
        '${before ?? 'None on record.'}\n\n'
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
    _soon?.cancel();
    readingNow.dispose();
    loadNow.dispose();
    staleSeconds.dispose();
    super.dispose();
  }
}

String _plain(Object error) =>
    error is HwException ? error.toString() : 'Something went wrong: $error';
