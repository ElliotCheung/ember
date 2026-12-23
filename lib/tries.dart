import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'app_settings.dart';

/// One change Ember asked the computer for, and what came of it.
class Try {
  final DateTime at;

  /// What was asked, in Ember's words: "Fan mode Quiet".
  final String what;

  /// What came back when it failed, as it can be passed on; null when the
  /// change was confirmed, or while there is no answer yet.
  String? problem;

  /// Whether an answer, good or bad, has come.
  bool answered = false;

  /// The failure as the page was told it, to find this entry again.
  String? _told;

  Try(this.at, this.what);

  String get outcome =>
      problem ?? (answered ? 'done, and read back' : 'no answer yet');

  @override
  String toString() => '${_stamp(at)}  $what: $outcome';
}

String _two(int n) => n.toString().padLeft(2, '0');
String _stamp(DateTime at) =>
    '${at.year}-${_two(at.month)}-${_two(at.day)} '
    '${_two(at.hour)}:${_two(at.minute)}:${_two(at.second)}';

/// [text] without what could tell who somebody is: the folders of a file's
/// path (Windows puts the person's name in them), network addresses, and
/// this computer's and this person's names. The firmware's and the driver's
/// own words hold none of these; an error from Windows can.
String withoutNames(String text, {Map<String, String>? environment}) {
  final names = environment ?? Platform.environment;
  var out = text
      .replaceAll(
        RegExp(r'''(?:[A-Za-z]:|\\\\[^\\\s]+)\\(?:[^\\'"\r\n:*?<>|]+\\)*'''),
        '',
      )
      .replaceAll(
        RegExp(r'\b(?:[0-9a-f]{2}[:-]){5}[0-9a-f]{2}\b', caseSensitive: false),
        '(address)',
      )
      .replaceAll(RegExp(r'\b\d{1,3}(?:\.\d{1,3}){3}\b'), '(address)');
  for (final key in const ['COMPUTERNAME', 'USERNAME', 'USERDOMAIN']) {
    final name = names[key];
    if (name == null || name.length < 2) continue;
    out = out.replaceAll(RegExp('\\b${RegExp.escape(name)}\\b'), '(name)');
  }
  return out;
}

/// Every change tried in this run, in order: when, what was asked, and what
/// the computer said. The hardware report prints it, so a change that
/// failed can be passed on after its message has gone.
///
/// With a [path] it is also kept in a file, written whole and on another
/// isolate at every step, so that it is there after Ember has closed or the
/// computer has stopped. The file holds this run and the run before it.
class Tries {
  final String? path;
  final String version;
  final DateTime Function() _clock;
  final DateTime started;

  Tries({this.path, this.version = '', DateTime Function()? clock})
    : _clock = clock ?? DateTime.now,
      started = (clock ?? DateTime.now)() {
    if (path != null) _loaded = _load();
  }

  /// The most that are kept; the oldest go first.
  static const most = 200;

  final _all = <Try>[];
  int _dropped = 0;

  List<Try> get all => List.unmodifiable(_all);

  /// The list of the run before this one, as it was written then; null when
  /// there is none.
  String? before;

  late final Future<void> _loaded;

  Future<void> _load() async {
    try {
      final text = (await File(path!).readAsString()).trim();
      if (text.isEmpty) return;
      // That run's own list comes first, then the one before it.
      before = text.split(RegExp(r'\r?\n\r?\n(?=Ember )')).first.trim();
    } on Object {
      // No file yet, or one that cannot be read: there is no run before.
    }
  }

  /// Notes that [what] is being asked for. It is written down before the
  /// answer comes, so a request that stops the computer is on record too.
  Try begin(String what) {
    final one = Try(_clock(), withoutNames(what));
    _all.add(one);
    if (_all.length > most) {
      _all.removeAt(0);
      _dropped++;
    }
    _save();
    return one;
  }

  /// Notes how [one] ended: with [problem], or well when that is null.
  void end(Try one, String? problem) {
    if (one.answered && one._told == problem) return;
    one
      ..answered = true
      .._told = problem
      ..problem = problem == null ? null : 'failed. ${withoutNames(problem)}';
    _save();
  }

  /// The entry behind [problem], as text to select and copy; null when no
  /// change failed with those words.
  String? detailsOf(String problem) {
    for (final one in _all.reversed) {
      if (one._told == problem) {
        return '$one${version.isEmpty ? '' : '\nEmber $version'}';
      }
    }
    return null;
  }

  /// This run's list, one line for each.
  String describe() {
    if (_all.isEmpty) return 'Nothing was changed.';
    return [
      if (_dropped > 0) '($_dropped earlier ones left out)',
      for (final one in _all) '$one',
    ].join('\n');
  }

  /// [before], once it has been read.
  Future<String?> readBefore() async {
    if (path != null) await _loaded;
    return before;
  }

  bool _dirty = false;
  Future<void>? _saving;

  void _save() {
    if (path == null) return;
    _dirty = true;
    _saving ??= _work();
  }

  Future<void> _work() async {
    // What is there from the last run is read before it is written over.
    await _loaded;
    while (_dirty) {
      _dirty = false;
      final text = [
        'Ember $version, changes tried in the run that started '
            '${_stamp(started)}\n${describe()}',
        ?before,
      ].join('\n\n');
      try {
        await _write(path!, '$text\n');
      } on Object {
        // The list is still in the report; only the copy on disk is missing.
      }
    }
    _saving = null;
  }

  /// Waits until everything noted so far is in the file.
  Future<void> flush() async {
    while (_saving != null) {
      await _saving;
    }
  }

  static Future<void> _write(String path, String text) =>
      Isolate.run(() => writeFileWhole(path, text));

  /// Where the window keeps its list, beside the settings.
  static String? get defaultPath {
    final settings = AppSettings.defaultPath;
    return settings == null
        ? null
        : '${File(settings).parent.path}\\last-run.txt';
  }
}
