import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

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

/// What the runner tells the app about its window, and the two things the
/// app tells it back. Without that runner (in tests, unless they stand in
/// for it) the window counts as seen and nothing is asked.
///
/// Whether the window can be seen comes from two places: Flutter says when
/// it is minimised or hidden, and the runner says when nobody is connected
/// to this Windows session, as after a Remote Desktop session is left.
class WindowWatch {
  static const _channel = MethodChannel(windowChannel);

  /// Called with whether anybody can see the window, when that changes.
  final ValueChanged<bool> onSeen;

  /// The person asked to close the window while [askBeforeClose] was on.
  /// Only [close] closes it then.
  final Future<void> Function()? onCloseAsked;

  /// Windows is ending the session. It waits a few seconds for this.
  final Future<void> Function()? onSessionEnding;

  late final AppLifecycleListener _lifecycle;
  bool _shown = true, _connected = true, _disposed = false;

  /// The runner has said something newer than what is being asked of it.
  bool _told = false;

  WindowWatch({required this.onSeen, this.onCloseAsked, this.onSessionEnding}) {
    final now = WidgetsBinding.instance.lifecycleState;
    _shown = now == null || _visible(now);
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) => _set(shown: _visible(state)),
    );
    _channel.setMethodCallHandler(_hear);
    if (!_shown) onSeen(false);
    unawaited(_askSession());
  }

  static bool _visible(AppLifecycleState state) =>
      state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;

  bool get seen => _shown && _connected;

  Future<void> _askSession() async {
    final connected = await WidgetWindow._ask<bool>('sessionConnected');
    if (connected != null && !_told) _set(connected: connected);
  }

  Future<Object?> _hear(MethodCall call) async {
    switch (call.method) {
      case 'session':
        _told = true;
        _set(connected: call.arguments == true);
      case 'closeAsked':
        await onCloseAsked?.call();
      case 'sessionEnding':
        await onSessionEnding?.call();
      default:
        throw MissingPluginException();
    }
    return null;
  }

  void _set({bool? shown, bool? connected}) {
    if (_disposed) return;
    final before = seen;
    _shown = shown ?? _shown;
    _connected = connected ?? _connected;
    if (seen != before) onSeen(seen);
  }

  bool _asking = false;

  /// Whether closing the window is to be asked about first.
  void askBeforeClose(bool ask) {
    if (ask == _asking) return;
    _asking = ask;
    unawaited(WidgetWindow._ask<void>('askBeforeClose', ask));
  }

  /// Closes the window without asking again.
  Future<void> close() => WidgetWindow.close();

  void dispose() {
    _disposed = true;
    _lifecycle.dispose();
    _channel.setMethodCallHandler(null);
  }
}
