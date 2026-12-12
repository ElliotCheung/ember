import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

enum ThemeChoice { system, light, dark }

/// The person's preferences, kept in `%LOCALAPPDATA%\Ember\settings.json`:
/// the theme, and where the desktop widget was last put. Nothing about the
/// hardware is stored: the lights live in the firmware, and fan and power
/// modes are read from the computer each time.
class AppSettings extends ChangeNotifier {
  final String? path;
  ThemeChoice _theme;

  /// Where the desktop widget's top left corner was last put, in screen
  /// pixels; null until it has been moved.
  (int, int)? _widgetAt;

  AppSettings._(this.path, this._theme, [this._widgetAt]);

  /// In-memory settings, for tests and when no profile folder exists.
  factory AppSettings.memory({ThemeChoice theme = ThemeChoice.system}) =>
      AppSettings._(null, theme);

  factory AppSettings.load() {
    final local = Platform.environment['LOCALAPPDATA'];
    if (local == null || local.isEmpty) return AppSettings.memory();
    return AppSettings.at('$local\\Ember\\settings.json');
  }

  /// The settings kept in the file at [path].
  factory AppSettings.at(String path) {
    final json = _read(path);
    final at = json['widgetAt'];
    return AppSettings._(
      path,
      ThemeChoice.values.firstWhere(
        (t) => t.name == json['theme'],
        orElse: () => ThemeChoice.system,
      ),
      at is List && at.length == 2 && at[0] is int && at[1] is int
          ? (at[0] as int, at[1] as int)
          : null,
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
    notifyListeners();
    _save();
  }

  (int, int)? get widgetAt => _widgetAt;
  set widgetAt((int, int)? value) {
    if (value == _widgetAt) return;
    _widgetAt = value;
    notifyListeners();
    _save();
  }

  /// The window and the widget are separate programs sharing one file, so
  /// each writes only what it changed over what is there now.
  void _save() {
    final target = path;
    if (target == null) return;
    try {
      final json = _read(target)..['theme'] = _theme.name;
      final at = _widgetAt;
      if (at != null) json['widgetAt'] = [at.$1, at.$2];
      File(target)
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(jsonEncode(json));
    } on Object {
      // Preferences are a convenience; the app works without saving them.
    }
  }
}
