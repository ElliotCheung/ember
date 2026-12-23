import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../app_settings.dart';
import '../hw/raw.dart';
import 'link.dart';
import 'output.dart';
import 'runner.dart';
import 'sim_screen.dart';

/// `ember.exe --screen`: keeps the USB screen up to date until it is
/// switched off in the window, then ends. It has no window of its own.
///
/// With [demo] it draws for a pretend screen and touches no USB device:
/// the 3.5-inch one, or with [large] the 5.2-inch one. [dump] then names a
/// PNG file to write what that screen shows after a few pictures, which is
/// how the build machine checks that drawing works with no window on any
/// monitor.
Future<void> runScreen(
  Backend backend, {
  required bool demo,
  bool large = false,
  String? dump,
}) async {
  final sim = demo
      ? SimScreen(kind: large ? ScreenKind.large : ScreenKind.small)
      : null;
  final ScreenOutput output = sim == null ? IsolateOutput() : InlineOutput(sim);
  // One copy for the whole run, read again before each picture: when the
  // file cannot be read at that moment, it still holds what was last read.
  final kept = demo ? AppSettings.memory(screenOn: true) : AppSettings.load();
  final runner = ScreenRunner(
    backend: backend,
    output: output,
    settings: () => kept..reload(),
    host: Platform.localHostname,
    statusPath: demo ? null : screenStatusPath,
    addresses: demo
        ? () async => const [
            (name: 'Tailscale', address: '100.101.4.7'),
            (name: 'Ethernet', address: '192.168.1.20'),
          ]
        : null,
  );
  // Asked to close, as the installer does before it replaces the files:
  // leave the screen dark, not showing numbers that have stopped moving.
  final listener = AppLifecycleListener(
    onExitRequested: () async {
      runner.leave();
      await output.close();
      return ui.AppExitResponse.exit;
    },
  );
  await runner.run(stopAfter: dump != null && sim != null ? 3 : null);
  if (dump != null && sim != null) {
    final kind = sim.kind;
    await writePng(sim.rgba(), kind.width, kind.height, dump);
  }
  await output.close();
  listener.dispose();
  exit(0);
}
