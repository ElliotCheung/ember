import 'package:flutter/foundation.dart';

/// How long one kind of request to the computer has taken in this run.
class Timing {
  final String what;
  Timing(this.what);

  int count = 0, failed = 0;
  Duration last = Duration.zero, longest = Duration.zero, total = Duration.zero;

  /// The longest it waited behind other requests before it was sent.
  Duration longestWait = Duration.zero;

  Duration get usual => count == 0 ? Duration.zero : total ~/ count;
}

/// A record of every round trip to the computer: asked, answered, how long.
///
/// It costs a stopwatch per request. The hardware report prints it, a
/// listener (a debug overlay, a log) hears of each one as it ends, and a
/// debug build says so in the console when one was slow.
class Timings extends ChangeNotifier {
  final _by = <String, Timing>{};

  /// A round trip at least this long is worth a line in a debug console.
  static const slow = Duration(seconds: 1);

  /// The last request that ended, for a listener.
  ({String what, Duration took, Duration waited, bool ok})? last;

  Iterable<Timing> get all => _by.values;
  Timing? of(String what) => _by[what];

  void add(
    String what,
    Duration took, {
    Duration waited = Duration.zero,
    required bool ok,
  }) {
    final t = _by.putIfAbsent(what, () => Timing(what));
    t.count++;
    if (!ok) t.failed++;
    t.last = took;
    t.total += took;
    if (took > t.longest) t.longest = took;
    if (waited > t.longestWait) t.longestWait = waited;
    last = (what: what, took: took, waited: waited, ok: ok);
    assert(() {
      if (took >= slow || !ok) {
        debugPrint(
          'ember: $what ${ok ? 'took' : 'failed after'} '
          '${took.inMilliseconds} ms'
          '${waited > Duration.zero ? ' (waited ${waited.inMilliseconds} ms)' : ''}',
        );
      }
      return true;
    }());
    notifyListeners();
  }

  /// One line for each kind of request, for the hardware report.
  String describe() {
    if (_by.isEmpty) return 'Nothing has been asked yet.';
    final lines = [
      for (final t in _by.values)
        '${t.what}: ${t.count} ${t.count == 1 ? 'time' : 'times'}, '
            'usually ${t.usual.inMilliseconds} ms, '
            'longest ${t.longest.inMilliseconds} ms, '
            'last ${t.last.inMilliseconds} ms'
            '${t.longestWait >= const Duration(milliseconds: 50) ? ', waited up to ${t.longestWait.inMilliseconds} ms for its turn' : ''}'
            '${t.failed == 0 ? '' : ', ${t.failed} without an answer'}',
    ];
    return lines.join('\n');
  }
}
