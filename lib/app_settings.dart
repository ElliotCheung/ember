import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

enum ThemeChoice { system, light, dark }

/// The person's preferences, kept in `%LOCALAPPDATA%\Ember\settings.json`.
/// Nothing about the hardware is stored: the lights live in the firmware,
/// and fan and power modes are read from the computer each time.
class AppSettings extends ChangeNotifier {
  final String? path;
  ThemeChoice _theme;

  AppSettings._(this.path, this._theme);

  /// In-memory settings, for tests and when no profile folder exists.
  factory AppSettings.memory({ThemeChoice theme = ThemeChoice.system}) =>
      AppSettings._(null, theme);

  factory AppSettings.load() {
    final local = Platform.environment['LOCALAPPDATA'];
    if (local == null || local.isEmpty) return AppSettings.memory();
    final path = '$local\\Ember\\settings.json';
    var theme = ThemeChoice.system;
    try {
      final json = jsonDecode(File(path).readAsStringSync());
      if (json is Map) {
        theme = ThemeChoice.values.firstWhere(
          (t) => t.name == json['theme'],
          orElse: () => ThemeChoice.system,
        );
      }
    } on Object {
      // No file yet, or one that cannot be read: start from the defaults.
    }
    return AppSettings._(path, theme);
  }

  ThemeChoice get theme => _theme;
  set theme(ThemeChoice value) {
    if (value == _theme) return;
    _theme = value;
    notifyListeners();
    _save();
  }

  void _save() {
    final target = path;
    if (target == null) return;
    try {
      File(target)
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(jsonEncode({'theme': _theme.name}));
    } on Object {
      // Preferences are a convenience; the app works without saving them.
    }
  }
}
