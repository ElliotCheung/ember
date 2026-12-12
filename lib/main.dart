import 'dart:io';

import 'package:flutter/widgets.dart';

import 'app.dart';
import 'app_settings.dart';
import 'hw/native.dart';
import 'hw/raw.dart';
import 'hw/sim.dart';

/// `ember.exe` talks to this computer. `ember.exe --demo` shows the same
/// screens against a pretend NUC and touches nothing.
void main(List<String> arguments) {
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
  runApp(
    EmberApp(
      settings: AppSettings.load(),
      backend: backend,
      startupProblem: problem,
    ),
  );
}
