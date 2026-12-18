import 'dart:async';

import 'package:fluent_ui/fluent_ui.dart';

import 'app_settings.dart';
import 'hub.dart';
import 'hw/raw.dart';
import 'screen/control.dart';
import 'ui/shell.dart';
import 'ui/theme.dart';
import 'ui/widgets/common.dart';
import 'ui/window_frame.dart';
import 'version.dart';

class EmberApp extends StatefulWidget {
  final AppSettings settings;
  final Backend backend;

  /// Why the real hardware could not be reached at start, if it could not.
  final String? startupProblem;
  const EmberApp({
    super.key,
    required this.settings,
    required this.backend,
    this.startupProblem,
  });

  @override
  State<EmberApp> createState() => _EmberAppState();
}

class _EmberAppState extends State<EmberApp> {
  late final Hub _hub = Hub(widget.backend, version: appVersion);

  @override
  void initState() {
    super.initState();
    // Reading only: nothing is written to the computer at start.
    if (widget.startupProblem == null) {
      unawaited(_hub.refresh());
      // The one thing started here is the USB screen's program, and only
      // when it was switched on earlier and is not running now.
      unawaited(
        reviveScreen(widget.settings, screenControlFor(widget.backend)),
      );
    }
  }

  @override
  void dispose() {
    _hub.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.settings,
    builder: (context, _) => FluentApp(
      title: 'Ember',
      debugShowCheckedModeBanner: false,
      themeMode: switch (widget.settings.theme) {
        ThemeChoice.system => ThemeMode.system,
        ThemeChoice.light => ThemeMode.light,
        ThemeChoice.dark => ThemeMode.dark,
      },
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      builder: (context, child) => WindowFrameTheme(
        channel: windowChannel,
        child: child ?? const SizedBox.shrink(),
      ),
      home: widget.startupProblem == null
          ? AppShell(hub: _hub, settings: widget.settings)
          : StartupProblem(
              title: 'Ember could not start',
              text:
                  'The part of Ember that talks to this computer did not '
                  'load. Keep ember.exe together with the files it came '
                  'with, in the same folder, and start it again. To look '
                  'around without the hardware, start it with --demo.',
              details: widget.startupProblem,
            ),
    ),
  );
}
