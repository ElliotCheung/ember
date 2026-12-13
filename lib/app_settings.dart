import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

enum ThemeChoice { system, light, dark }

/// The person's preferences, kept in `%LOCALAPPDATA%\Ember\settings.json`:
/// the theme, where the desktop widget was last put, and whether and how
/// the USB screen is used. Nothing about the NUC's own hardware is stored:
/// the lights live in the firmware, and fan and power modes are read from
/// the computer each time.
class AppSettings extends ChangeNotifier {
  final String? path;
  ThemeChoice _theme;

  /// Where the desktop widget's top left corner was last put, in screen
  /// pixels; null until it has been moved.
  (int, int)? _widgetAt;

  bool _screenOn;
  int _screenBrightness;
  bool _screenFlipped;

  /// What this program changed since it started. The window, the widget
  /// and the USB screen are separate programs sharing one file, so each
  /// writes only these over what is there now.
  final _changed = <String>{};

  AppSettings._(
    this.path,
    this._theme, [
    this._widgetAt,
    this._screenOn = false,
    this._screenBrightness = 60,
    this._screenFlipped = false,
  ]);

  /// In-memory settings, for tests and when no profile folder exists.
  factory AppSettings.memory({
    ThemeChoice theme = ThemeChoice.system,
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
    final json = _read(path);
    final at = json['widgetAt'];
    final brightness = json['screenBrightness'];
    return AppSettings._(
      path,
      ThemeChoice.values.firstWhere(
        (t) => t.name == json['theme'],
        orElse: () => ThemeChoice.system,
      ),
      at is List && at.length == 2 && at[0] is int && at[1] is int
          ? (at[0] as int, at[1] as int)
          : null,
      json['screenOn'] == true,
      brightness is int ? brightness.clamp(10, 100) : 60,
      json['screenFlipped'] == true,
    );
  }

  static Map<String, dynamic> _read(String path) {
    try {
      final json = jsonDecode(File(path).readAsStringSync());
      if (json is Map<String, dynamic>) return json;
    } on Object {
      // No file yet, or one that cannot be read: start from the defaults.
    }
    return {};
  }

  ThemeChoice get theme => _theme;
  set theme(ThemeChoice value) {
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

  void _save(String key) {
    notifyListeners();
    _changed.add(key);
    final target = path;
    if (target == null) return;
    try {
      final json = _read(target);
      final at = _widgetAt;
      final mine = <String, Object?>{
        'theme': _theme.name,
        'widgetAt': at == null ? null : [at.$1, at.$2],
        'screenOn': _screenOn,
        'screenBrightness': _screenBrightness,
        'screenFlipped': _screenFlipped,
      };
      for (final changed in _changed) {
        final value = mine[changed];
        value == null ? json.remove(changed) : json[changed] = value;
      }
      File(target)
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(jsonEncode(json));
    } on Object {
      // Preferences are a convenience; the app works without saving them.
    }
  }
}
