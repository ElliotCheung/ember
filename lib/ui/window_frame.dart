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
