import 'dart:io';

import 'package:flutter/widgets.dart';

import 'app.dart';
import 'app_settings.dart';
import 'hw/native.dart';
import 'hw/raw.dart';
import 'hw/sim.dart';
import 'screen/program.dart';
import 'tries.dart';
import 'ui/desk_widget.dart';
import 'ui/window_frame.dart';

/// `ember.exe` talks to this computer. `ember.exe --demo` shows the same
/// screens against a pretend NUC and touches nothing. `ember.exe --widget`
/// is the small desktop widget, which only reads. `ember.exe --screen` has no
/// window: it keeps the USB screen showing this computer's numbers.
Future<void> main(List<String> arguments) async {
  WidgetsFlutterBinding.ensureInitialized();
  final demo = arguments.contains('--demo') || !Platform.isWindows;
  Backend backend;
  String? problem;
  if (demo) {
    backend = SimBackend();
  } else {
    try {
      NativeHw(); // Fails here, in plain words, if the helper cannot load.
      backend = NativeBackend();
    } on Object catch (error) {
      problem = '$error';
      backend = SimBackend();
    }
  }
  if (arguments.contains('--screen')) {
    // Without the helper there is no way to reach a screen, and no window
    // to say so in.
    if (problem != null) exit(1);
    final dump = arguments.where((a) => a.startsWith('--dump=')).firstOrNull;
    await runScreen(
      backend,
      demo: demo,
      large: arguments.contains('--large'),
      dump: dump?.substring(7),
    );
    return;
  }
  final settings = AppSettings.load();
  if (arguments.contains('--widget')) {
    // Back where it was left, before it is first shown.
    final at = settings.widgetAt;
    if (at != null) await WidgetWindow.place(at.$1, at.$2);
    runApp(DeskWidgetApp(settings: settings, backend: backend));
    return;
  }
  runApp(
    EmberApp(
      settings: settings,
      backend: backend,
      startupProblem: problem,
      // What is chosen on a pretend NUC is not kept for the real one.
      choices: backend.demo ? AppSettings.memory() : settings,
      triesPath: backend.demo ? null : Tries.defaultPath,
    ),
  );
}
