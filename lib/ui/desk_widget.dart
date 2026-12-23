import 'dart:async';
import 'dart:math' as math;

import 'package:fluent_ui/fluent_ui.dart';

import '../app_settings.dart';
import '../hub.dart';
import '../hw/cooling.dart';
import '../hw/raw.dart';
import '../launch.dart';
import '../version.dart';
import 'art_ink.dart';
import 'theme.dart';
import 'widgets/common.dart';
import 'widgets/kit.dart';
import 'window_frame.dart';

/// `ember.exe --widget`: a small window that stays on top of the desktop
/// and keeps the readings in view. It only reads; it has no controls for
/// the fans, the power mode or the lights.
class DeskWidgetApp extends StatefulWidget {
  final AppSettings settings;
  final Backend backend;
  const DeskWidgetApp({
    super.key,
    required this.settings,
    required this.backend,
  });

  @override
  State<DeskWidgetApp> createState() => _DeskWidgetAppState();
}

class _DeskWidgetAppState extends State<DeskWidgetApp> {
  late final Hub _hub = Hub(
    widget.backend,
    version: appVersion,
    readOnly: true,
  );
  late final WindowWatch _window;

  @override
  void initState() {
    super.initState();
    _window = WindowWatch(onSeen: (seen) => _hub.seen = seen);
    // Reading only. The first read finds out whether fans and controller
    // temperatures can be had; after that it is one reading every 2 seconds.
    unawaited(_hub.refresh().whenComplete(() => _hub.watching = true));
  }

  @override
  void dispose() {
    _window.dispose();
    _hub.dispose();
    super.dispose();
  }

  Future<void> _drag() async {
    final at = await WidgetWindow.drag();
    if (at != null) widget.settings.widgetAt = at;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.settings,
    builder: (context, _) => FluentApp(
      title: 'Ember widget',
      debugShowCheckedModeBanner: false,
      themeMode: switch (widget.settings.theme) {
        ThemeChoice.system => ThemeMode.system,
        ThemeChoice.light => ThemeMode.light,
        ThemeChoice.dark => ThemeMode.dark,
      },
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      home: DeskWidget(
        hub: _hub,
        onDrag: _drag,
        onOpen: () => launchEmber(_hub.demo ? const ['--demo'] : const []),
        onClose: WidgetWindow.close,
      ),
    ),
  );
}

String _thousands(int n) {
  final digits = '$n';
  final out = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
    out.write(digits[i]);
  }
  return '$out';
}

/// The widget's face: processor load large with its last two minutes
/// beside it, then whichever of temperature, graphics, memory and fan the
/// computer gives.
class DeskWidget extends StatelessWidget {
  final Hub hub;
  final VoidCallback onDrag, onOpen, onClose;

  /// The largest the widget's text gets, whatever Windows asks for. Its
  /// window is filled at the usual size, so until that window can be made
  /// larger the text here does not grow at all; the main window's does.
  static const maxTextScale = 1.0;
  const DeskWidget({
    super.key,
    required this.hub,
    required this.onDrag,
    required this.onOpen,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      hub,
      hub.readingNow,
      hub.loadNow,
      hub.staleSeconds,
    ]),
    builder: (context, _) {
      final r = hub.reading;
      final temps = r.temperatures;
      final celsius = temps != null && temps.cpu > 0
          ? temps.cpu
          : r.zone?.round();
      final gpu = r.gpus.firstOrNull;
      final gpuCelsius =
          gpu?.celsius ?? (temps != null && temps.dgpu > 0 ? temps.dgpu : null);
      final fan = r.fans.firstOrNull;
      final used = r.memoryUsed;
      final state = hub.cooling;
      final level = state?.fanLevel, mode = state?.activeMode;
      // What the fans are doing, when the controller can be read.
      final fans = level != null
          ? 'Fans held at $level %'
          : state?.fixedSpeed == true
          ? 'A fan is held'
          : mode != null
          ? 'Fans on ${fanModeName(mode)}'
          : null;
      final facts = <(String, String)>[
        if (celsius != null) ('Temperature', '$celsius °C'),
        if (used != null) ('Memory', '${(used * 100).round()}%'),
        if (gpu?.load != null || gpuCelsius != null)
          (
            'Graphics',
            [
              if (gpu?.load != null) '${gpu!.load}%',
              if (gpuCelsius != null) '$gpuCelsius °C',
            ].join('  '),
          ),
        if (fan != null) ('Fan', '${_thousands(fan.rpm)} rpm'),
      ];
      // The widget's window is one small fixed size: see [maxTextScale].
      final media = MediaQuery.of(context);
      return MediaQuery(
        data: media.copyWith(
          textScaler: media.textScaler.clamp(maxScaleFactor: maxTextScale),
        ),
        child: Builder(
          builder: (context) => GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanStart: (_) => onDrag(),
            child: Container(
              decoration: BoxDecoration(
                color: context.card,
                border: Border.all(color: context.stroke),
              ),
              padding: const EdgeInsets.fromLTRB(14, 8, 8, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Image.asset('images/mark.png', width: 16, height: 16),
                      const SizedBox(width: 7),
                      Text('Ember', style: context.serif(14)),
                      if (hub.demo) ...[
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            'pretend NUC',
                            style: context.caption,
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.fade,
                          ),
                        ),
                      ],
                      const SizedBox(width: 8),
                      const Spacer(),

                      _Corner(
                        key: const ValueKey('widget-open'),
                        icon: AppIcons.window,
                        tip: 'Open Ember',
                        onPressed: onOpen,
                      ),
                      _Corner(
                        key: const ValueKey('widget-close'),
                        icon: AppIcons.close,
                        tip: 'Close the widget',
                        onPressed: onClose,
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        SizedBox(
                          width: 92,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Processor', style: context.caption),
                              Text.rich(
                                key: const ValueKey('widget-load'),
                                TextSpan(
                                  text: r.cpuLoad == null
                                      ? '–'
                                      : r.cpuLoad!.toStringAsFixed(0),
                                  style: context.serif(30),
                                  children: [
                                    TextSpan(
                                      text: ' %',
                                      style: context.bodySecondary,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (fans != null)
                                Text(
                                  fans,
                                  key: const ValueKey('widget-fans'),
                                  textAlign: TextAlign.end,
                                  style: context.caption,
                                  maxLines: 1,
                                  softWrap: false,
                                  overflow: TextOverflow.fade,
                                ),
                              Sparkline(hub.load),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  for (var i = 0; i < facts.length; i += 2)
                    Padding(
                      padding: const EdgeInsets.only(top: 4, right: 6),
                      child: Row(
                        children: [
                          Expanded(child: _Fact(facts[i])),
                          const SizedBox(width: 16),
                          Expanded(
                            child: i + 1 < facts.length
                                ? _Fact(facts[i + 1])
                                : const SizedBox.shrink(),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _Fact extends StatelessWidget {
  final (String, String) fact;
  const _Fact(this.fact);
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    // The number comes first: the label gets what room is left, and a
    // number too long for the whole row fades instead of spilling over.
    builder: (context, box) => Row(
      children: [
        Expanded(
          child: Text(
            fact.$1,
            style: context.caption,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.fade,
          ),
        ),
        const SizedBox(width: 6),
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: math.max(0, box.maxWidth - 6)),
          child: Text(
            fact.$2,
            style: context.factValue,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.fade,
          ),
        ),
      ],
    ),
  );
}

/// A quiet button in the widget's corner.
class _Corner extends StatelessWidget {
  final IconData icon;
  final String tip;
  final VoidCallback onPressed;
  const _Corner({
    super.key,
    required this.icon,
    required this.tip,
    required this.onPressed,
  });
  @override
  Widget build(BuildContext context) => Tooltip(
    message: tip,
    child: Semantics(
      button: true,
      label: tip,
      child: HoverButton(
        onPressed: onPressed,
        builder: (context, states) => FocusBorder(
          focused: states.isFocused,
          child: Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              color: states.isHovered ? context.subtle : null,
              borderRadius: BorderRadius.circular(5),
            ),
            child: Icon(
              icon,
              size: 14,
              color: states.isHovered
                  ? context.fluent.resources.textFillColorPrimary
                  : context.text3,
            ),
          ),
        ),
      ),
    ),
  );
}
