import 'dart:async';
import 'dart:isolate';

import 'raw.dart';

/// Opens the hardware inside the worker. A top-level or static function,
/// because it is sent to another isolate.
typedef HwOpen = RawHw Function();

typedef _Job = Object? Function(RawHw hw);

/// Runs hardware calls on one isolate that lives as long as it answers.
///
/// The helper DLL is opened once, in that isolate, and every call after
/// the first finds it open. A call that takes longer than its time is given
/// up: an isolate that is stuck inside the firmware or the driver cannot be
/// stopped, so it is left behind and the next call starts a fresh one. The
/// window is never the one that waits.
class HwWorker {
  HwWorker(this.open);
  final HwOpen open;

  _Line? _line;

  /// How many isolates have been started: one, unless a call was given up.
  int started = 0;

  /// Runs [task] with the worker's [RawHw]. [task] must be a top-level or
  /// static function, and [argument] and the answer must be things one
  /// isolate can send another. Throws [HwTimeout] when [timeout] passes
  /// with no answer.
  Future<T> run<A, T>(
    T Function(RawHw hw, A argument) task,
    A argument, {
    Duration? timeout,
  }) async {
    var line = _line;
    if (line == null) {
      line = _line = _Line(open);
      started++;
    }
    final asked = line.ask(_bind(task, argument));
    if (timeout == null) return await asked as T;
    try {
      return await asked.timeout(timeout) as T;
    } on TimeoutException {
      // Whatever else was waiting on that isolate waits on nothing now.
      if (identical(_line, line)) _line = null;
      line.abandon(HwTimeout(timeout));
      throw HwTimeout(timeout);
    }
  }

  /// Ends the worker. A later call starts a new one.
  void close() {
    _line?.abandon(const HwException('Ember is closing'));
    _line = null;
  }

  // Made here and not in [run], so that what is sent holds the task and
  // its argument and nothing else that happened to be in scope.
  static _Job _bind<A, T>(T Function(RawHw hw, A argument) task, A argument) =>
      (hw) => task(hw, argument);
}

/// One worker isolate and what is waiting for its answers.
class _Line {
  _Line(HwOpen open) {
    _answers.listen(_hear);
    _ready =
        Isolate.spawn(
          _serve,
          (_answers.sendPort, open),
          errorsAreFatal: false,
          debugName: 'ember hardware',
        ).then((isolate) {
          _isolate = isolate;
          if (_abandoned) isolate.kill(priority: Isolate.immediate);
          return _port.future;
        });
    // Nobody may be waiting when a start fails; each call hears of it.
    _ready.ignore();
  }

  final _answers = ReceivePort();
  final _port = Completer<SendPort>();
  final _waiting = <int, Completer<Object?>>{};
  late final Future<SendPort> _ready;
  Isolate? _isolate;
  var _next = 0;
  var _abandoned = false;

  void _hear(Object? message) {
    if (message is SendPort) {
      _port.complete(message);
      return;
    }
    final answer = message! as List<Object?>;
    final waiting = _waiting.remove(answer[0]! as int);
    if (waiting == null) return;
    if (answer[1]! as bool) {
      waiting.complete(answer[2]);
    } else {
      final trace = answer[3] as String?;
      waiting.completeError(
        answer[2]!,
        trace == null ? null : StackTrace.fromString(trace),
      );
    }
  }

  Future<Object?> ask(_Job job) async {
    final to = await _ready;
    if (_abandoned) throw const HwException('This computer did not answer');
    final id = _next++;
    final done = Completer<Object?>();
    _waiting[id] = done;
    to.send([id, job]);
    return done.future;
  }

  /// Gives the isolate up: it is asked to end, which it does when it comes
  /// back from the call it is in, if it ever does. Everything waiting for
  /// it fails with [error].
  void abandon(Object error) {
    if (_abandoned) return;
    _abandoned = true;
    _isolate?.kill(priority: Isolate.immediate);
    _answers.close();
    final waiting = _waiting.values.toList();
    _waiting.clear();
    for (final one in waiting) {
      if (!one.isCompleted) one.completeError(error);
    }
  }

  static void _serve((SendPort, HwOpen) start) {
    final (home, open) = start;
    final inbox = ReceivePort();
    home.send(inbox.sendPort);
    RawHw? hw;
    inbox.listen((message) {
      final request = message as List<Object?>;
      final id = request[0]! as int;
      try {
        final answer = (request[1]! as _Job)(hw ??= open());
        home.send([id, true, answer, null]);
      } on Object catch (error, trace) {
        try {
          home.send([id, false, error, '$trace']);
        } on Object {
          // An error that cannot be sent as it is: its words can.
          home.send([id, false, HwException('$error'), '$trace']);
        }
      }
    });
  }
}
