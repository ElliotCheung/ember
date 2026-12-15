import 'package:flutter/services.dart';

export 'package:paper_clay/window_frame.dart';

/// The method channel Ember's Windows runner listens on
/// (windows/runner/flutter_window.cpp): the title-bar tint and the desktop
/// widget's window.
const windowChannel = 'ember/window';

/// The small window the desktop widget lives in: no frame, always on top.
/// Outside that window (and in tests) these do nothing.
abstract final class WidgetWindow {
  static const _channel = MethodChannel(windowChannel);

  static Future<T?> _ask<T>(String method, [Object? argument]) async {
    try {
      return await _channel.invokeMethod<T>(method, argument);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Puts the widget's top left corner at a place on the screen, if that
  /// place is still on a screen.
  static Future<void> place(int x, int y) => _ask<void>('place', [x, y]);

  /// Lets the person drag the widget; answers where they left it.
  static Future<(int, int)?> drag() async {
    final at = await _ask<List<Object?>>('drag');
    if (at == null || at.length != 2) return null;
    final x = at[0], y = at[1];
    return x is int && y is int ? (x, y) : null;
  }

  static Future<void> close() => _ask<void>('close');
}
