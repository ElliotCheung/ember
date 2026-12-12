import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/services.dart';

/// The native window frame around the app.
///
/// The app paints solid surfaces of its own; the runner colours the title
/// bar to match them, and needs to know which brightness the app is in
/// because that can differ from the Windows setting.
abstract final class WindowFrame {
  static const _channel = MethodChannel('ember/window');

  static bool? _dark;

  /// Tints the title bar and frame to the app's theme.
  static Future<void> setDark(bool dark) async {
    if (_dark == dark) return;
    _dark = dark;
    try {
      await _channel.invokeMethod<void>('setDark', dark);
    } on MissingPluginException {
      // No runner (tests): nothing to tint.
    } on PlatformException {
      // Best effort: the frame keeps the system theme.
    }
  }
}

/// The small window the desktop widget lives in: no frame, always on top.
/// Outside that window (and in tests) these do nothing.
abstract final class WidgetWindow {
  static const _channel = MethodChannel('ember/window');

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

/// Tells the window frame the app's current brightness.
class WindowFrameTheme extends StatefulWidget {
  final Widget child;
  const WindowFrameTheme({super.key, required this.child});
  @override
  State<WindowFrameTheme> createState() => _WindowFrameThemeState();
}

class _WindowFrameThemeState extends State<WindowFrameTheme> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    WindowFrame.setDark(FluentTheme.of(context).brightness == Brightness.dark);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
