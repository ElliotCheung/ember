import 'dart:isolate';

import '../app_settings.dart';
import '../hw/raw.dart';
import '../launch.dart';
import 'native_link.dart';
import 'runner.dart';
import 'turing.dart';

/// What the window can do about the USB screen: start it, stop it, and
/// read how it is doing. The settings carry the rest.
abstract class ScreenControl {
  /// Starts the screen program now and at every sign-in.
  Future<void> start();

  /// Stops it starting at sign-in. The running one ends by itself once the
  /// setting is off.
  Future<void> stop();

  /// The screen program's last word, null when it is not running. Read
  /// off the window's thread: the window asks every two seconds.
  Future<ScreenStatus?> status();
}

/// The real thing: one value under this person's own `Run` key, and a
/// second copy of Ember started with `--screen`.
class RealScreenControl implements ScreenControl {
  @override
  Future<void> start() async {
    // The registry is asked from another isolate: the window does not wait
    // on Windows.
    await Isolate.run(() => nativeScreenStartup(1));
    await launchEmber(['--screen']);
  }

  @override
  Future<void> stop() async {
    await Isolate.run(() => nativeScreenStartup(2));
  }

  @override
  Future<ScreenStatus?> status() async {
    final path = screenStatusPath;
    return path == null ? null : readScreenStatusLater(path);
  }
}

/// For the demo and the tests: nothing is started and nothing is written
/// to Windows.
class PretendScreenControl implements ScreenControl {
  bool running = false;
  int starts = 0, stops = 0;

  @override
  Future<void> start() async {
    starts++;
    running = true;
  }

  @override
  Future<void> stop() async {
    stops++;
    running = false;
  }

  @override
  Future<ScreenStatus?> status() async => running
      ? const ScreenStatus(
          ScreenState.showing,
          port: 'COM7',
          model: 'USB Monitor 3.5',
        )
      : null;
}

/// Which of the two a window gets. Tests put their own in here.
ScreenControl Function(Backend backend) screenControlFor = (backend) =>
    backend.demo ? PretendScreenControl() : RealScreenControl();

/// The screen is switched on but its program is not running, as after an
/// update of Ember, which closes it: starts it again. A failure is left for
/// the USB screen page to tell, where the switch is.
Future<void> reviveScreen(AppSettings settings, ScreenControl control) async {
  if (!settings.screenOn || await control.status() != null) return;
  try {
    await control.start();
  } on Object {
    // The page shows "Starting" and its switch tries again.
  }
}
