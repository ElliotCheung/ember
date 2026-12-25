import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fluent_ui/fluent_ui.dart' show ThemeMode;
import 'package:flutter/foundation.dart';

import 'hw/cooling.dart';

/// Writes [text] to the file at [path] so that whoever reads that file sees
/// the old text or the new, never half of one: it is written beside the
/// file and moved over it. Another program reading the file at that moment
/// makes Windows refuse the move, so it is tried a few times. Throws
/// [FileSystemException] when it could not be done.
///
/// With [flush] Windows also puts the text on the disk before the move, so
/// it survives the power going out. A file that only says how things stand
/// this minute does not need that.
void writeFileWhole(String path, String text, {bool flush = true}) {
  final file = File(path)..parent.createSync(recursive: true);
  final beside = File('$path.$pid.tmp');
  try {
    beside.writeAsStringSync(text, flush: flush);
    for (var attempt = 0; ; attempt++) {
      try {
        beside.renameSync(file.path);
        return;
      } on FileSystemException {
        if (attempt >= 5) rethrow;
        sleep(Duration(milliseconds: 2 << attempt));
      }
    }
  } finally {
    try {
      if (beside.existsSync()) beside.deleteSync();
    } on FileSystemException {
      // A leftover beside the file is harmless; the next write replaces it.
    }
  }
}

/// Reads a JSON object from the file at [path]: `{}` when there is no such
/// file, and null when there is one that could not be read as an object
/// just now (another program has it, or it holds something else).
Map<String, dynamic>? readJsonFile(String path) {
  for (var attempt = 0; ; attempt++) {
    try {
      final json = jsonDecode(File(path).readAsStringSync());
      return json is Map<String, dynamic> ? json : null;
    } on PathNotFoundException {
      return {};
    } on Object {
      if (attempt >= 3) return null;
      sleep(Duration(milliseconds: 2 << attempt));
    }
  }
}

/// The person's preferences, kept in `%LOCALAPPDATA%\Ember\settings.json`:
/// the theme, where the desktop widget was last put, whether and how the
/// USB screen is used, and the fan mode and power preset last chosen here.
/// Those two are kept only to offer them again after a restart: what the
/// computer is doing is read from it each time, and nothing kept here is
/// ever applied by itself. A held fan level is never kept.
class AppSettings extends ChangeNotifier {
  final String? path;
  ThemeMode _theme;

  /// Where the desktop widget's top left corner was last put, in screen
  /// pixels; null until it has been moved.
  (int, int)? _widgetAt;

  bool _screenOn;
  int _screenBrightness = 60;
  bool _screenFlipped = false;

  FanChoice? _fanChoice;
  PowerChoice? _powerChoice;

  /// What this program changed since it started. The window, the widget
  /// and the USB screen are separate programs sharing one file, so each
  /// writes only these over what is there now.
  final _changed = <String>{};

  AppSettings._(
    this.path,
    this._theme, [
    this._widgetAt,
    this._screenOn = false,
  ]);

  /// In-memory settings, for tests and when no profile folder exists.
  factory AppSettings.memory({
    ThemeMode theme = ThemeMode.system,
    bool screenOn = false,
  }) => AppSettings._(null, theme, null, screenOn);

  /// Where the settings file is, or null when Windows gives no profile
  /// folder.
  static String? get defaultPath {
    final local = Platform.environment['LOCALAPPDATA'];
    return local == null || local.isEmpty
        ? null
        : '$local\\Ember\\settings.json';
  }

  factory AppSettings.load() {
    final path = defaultPath;
    return path == null ? AppSettings.memory() : AppSettings.at(path);
  }

  /// The settings kept in the file at [path].
  factory AppSettings.at(String path) {
    final settings = AppSettings._(path, ThemeMode.system);
    final json = readJsonFile(path);
    settings.readOk = json != null;
    if (json != null) settings._take(json);
    return settings;
  }

  /// Whether the file could be read the last time it was tried. When it
  /// could not, the values here are the last that were read (or, if none
  /// ever were, the defaults): nobody should act on a switch being off
  /// because of them.
  bool readOk = true;

  /// The file as it was last read whole: what a save builds on when the
  /// file cannot be read at that moment.
  Map<String, dynamic> _good = {};

  void _take(Map<String, dynamic> json) {
    _good = json;
    final at = json['widgetAt'];
    final brightness = json['screenBrightness'];
    _theme = ThemeMode.values.firstWhere(
      (t) => t.name == json['theme'],
      orElse: () => ThemeMode.system,
    );
    _widgetAt = at is List && at.length == 2 && at[0] is int && at[1] is int
        ? (at[0] as int, at[1] as int)
        : null;
    _screenOn = json['screenOn'] == true;
    _screenBrightness = brightness is int ? brightness.clamp(10, 100) : 60;
    _screenFlipped = json['screenFlipped'] == true;
    _fanChoice = switch (json['fanChoice']) {
      {'mode': final int mode, 'preset': final String preset}
          when mode >= 0 && mode < 3 =>
        FanChoice(mode, preset),
      _ => null,
    };
    _powerChoice = switch (json['powerChoice']) {
      {
        'name': final String name,
        'pl1': final int pl1,
        'pl2': final int pl2,
        'tau': final int tau,
      } =>
        PowerChoice(name, pl1, pl2, tau),
      _ => null,
    };
  }

  /// Reads the file again, for a program that follows what another one
  /// changes. False when the file could not be read: everything then stays
  /// as it was last read, and [readOk] says so.
  bool reload() {
    final target = path;
    if (target == null) return true;
    final json = readJsonFile(target);
    readOk = json != null;
    if (json == null) return false;
    final before = (
      _theme,
      _widgetAt,
      _screenOn,
      _screenBrightness,
      _screenFlipped,
    );
    _take(json);
    final after = (
      _theme,
      _widgetAt,
      _screenOn,
      _screenBrightness,
      _screenFlipped,
    );
    if (before != after) notifyListeners();
    return true;
  }

  ThemeMode get theme => _theme;
  set theme(ThemeMode value) {
    if (value == _theme) return;
    _theme = value;
    _save('theme');
  }

  (int, int)? get widgetAt => _widgetAt;
  set widgetAt((int, int)? value) {
    if (value == _widgetAt) return;
    _widgetAt = value;
    _save('widgetAt');
  }

  /// Whether the USB screen should be showing.
  bool get screenOn => _screenOn;
  set screenOn(bool value) {
    if (value == _screenOn) return;
    _screenOn = value;
    _save('screenOn');
  }

  /// The USB screen's backlight, from 10 to 100.
  int get screenBrightness => _screenBrightness;
  set screenBrightness(int value) {
    final next = value.clamp(10, 100);
    if (next == _screenBrightness) return;
    _screenBrightness = next;
    _save('screenBrightness');
  }

  /// Whether the USB screen's picture is turned upside down, for a screen
  /// standing with its cable on the other side.
  bool get screenFlipped => _screenFlipped;
  set screenFlipped(bool value) {
    if (value == _screenFlipped) return;
    _screenFlipped = value;
    _save('screenFlipped');
  }

  /// The fan mode last chosen in Ember and read back; null when none was,
  /// or when it was to be forgotten.
  FanChoice? get fanChoice => _fanChoice;
  set fanChoice(FanChoice? value) {
    final now = _fanChoice;
    if (value?.mode == now?.mode && value?.preset == now?.preset) return;
    _fanChoice = value;
    _save('fanChoice');
  }

  /// The power preset last chosen in Ember and read back, in the same way.
  PowerChoice? get powerChoice => _powerChoice;
  set powerChoice(PowerChoice? value) {
    final now = _powerChoice;
    if (value?.name == now?.name &&
        value?.pl1 == now?.pl1 &&
        value?.pl2 == now?.pl2 &&
        value?.tau == now?.tau) {
      return;
    }
    _powerChoice = value;
    _save('powerChoice');
  }

  Timer? _again;
  int _tries = 0;

  void _save(String key) {
    notifyListeners();
    _changed.add(key);
    _tries = 0;
    _write();
  }

  /// Whether a change is still waiting to reach the file.
  bool get unsaved => _again != null;

  /// Puts this program's changes over what the file holds now. The file is
  /// shared with Ember's other programs, so: one writer at a time (a lock
  /// file), the whole file or none of it (see [writeFileWhole]), and when
  /// the file cannot be read, over what was last read from it, never over
  /// nothing. A write Windows refuses is tried again shortly.
  void _write() {
    _again?.cancel();
    _again = null;
    final target = path;
    if (target == null) return;
    RandomAccessFile? lock;
    try {
      File(target).parent.createSync(recursive: true);
      try {
        lock = File('$target.lock').openSync(mode: FileMode.append)
          ..lockSync(FileLock.blockingExclusive);
      } on FileSystemException {
        // No lock to be had: the write is still whole, only not in turn.
      }
      final read = readJsonFile(target);
      final json = {...read ?? _good};
      final at = _widgetAt;
      final mine = <String, Object?>{
        'theme': _theme.name,
        'widgetAt': at == null ? null : [at.$1, at.$2],
        'screenOn': _screenOn,
        'screenBrightness': _screenBrightness,
        'screenFlipped': _screenFlipped,
        'fanChoice': switch (_fanChoice) {
          null => null,
          final fan => {'mode': fan.mode, 'preset': fan.preset},
        },
        'powerChoice': switch (_powerChoice) {
          null => null,
          final power => {
            'name': power.name,
            'pl1': power.pl1,
            'pl2': power.pl2,
            'tau': power.tau,
          },
        },
      };
      for (final changed in _changed) {
        final value = mine[changed];
        value == null ? json.remove(changed) : json[changed] = value;
      }
      writeFileWhole(target, jsonEncode(json));
      _good = json;
    } on Object {
      // Preferences are a convenience; the app works without saving them.
      // But a switch that was thrown should reach the other programs, so
      // try a few more times, a little later each time.
      if (++_tries <= 8) {
        _again = Timer(Duration(milliseconds: 40 * _tries), _write);
      }
    } finally {
      try {
        lock?.closeSync();
      } on FileSystemException {
        // Closing ends the lock either way.
      }
    }
  }

  @override
  void dispose() {
    _again?.cancel();
    _again = null;
    super.dispose();
  }
}
