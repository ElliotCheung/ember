import 'dart:async';
import 'dart:io';

import 'package:fluent_ui/fluent_ui.dart';

import '../../app_settings.dart';
import '../../hub.dart';
import '../../hw/monitor.dart';
import '../../hw/raw.dart';
import '../../screen/control.dart';
import '../../screen/link.dart';
import '../../screen/runner.dart';
import '../../screen/turing.dart';
import '../screen_panel.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/fan_art.dart';
import '../widgets/kit.dart';

Map<String, dynamic> _session(RawHw hw, void _) {
  try {
    return hw.session();
  } on HwException {
    return const {};
  }
}

/// The small USB screen: a 3.5-inch display on a data cable that shows this
/// computer's numbers with no video signal, so it goes on working while the
/// person is signed in from somewhere else.
class ScreenPage extends StatefulWidget {
  final Hub hub;
  final AppSettings settings;
  const ScreenPage({super.key, required this.hub, required this.settings});

  @override
  State<ScreenPage> createState() => _ScreenPageState();
}

class _ScreenPageState extends State<ScreenPage> {
  late final ScreenControl _control = screenControlFor(widget.hub.backend);
  Timer? _timer;
  ScreenStatus? _status;
  Map<String, dynamic> _sessionNow = const {};
  var _addresses = const <({String name, String address})>[];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_look());
    unawaited(reviveScreen(widget.settings, _control).then((_) => _look()));
    _timer = Timer.periodic(const Duration(seconds: 2), (_) {
      // Nobody can see the answer while the window is out of sight.
      if (widget.hub.seen) unawaited(_look());
    });
    unawaited(_surroundings());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  bool _looking = false;

  /// Asks how the screen program is doing. Nothing here waits for the
  /// disk on the window's thread, and a slow answer is not asked for
  /// twice.
  Future<void> _look() async {
    if (_looking) return;
    _looking = true;
    ScreenStatus? next;
    try {
      next = await _control.status();
    } on Object {
      next = null;
    } finally {
      _looking = false;
    }
    if (mounted && next != _status) setState(() => _status = next);
  }

  /// The brightness while the slider is being moved: shown at once, saved
  /// (and so sent to the screen) when the hand lets go.
  int? _brightness;

  /// What the preview needs beyond the monitor's numbers.
  Future<void> _surroundings() async {
    final session = await widget.hub.backend.run(_session, null);
    final addresses = widget.hub.demo
        ? const [
            (name: 'Tailscale', address: '100.101.4.7'),
            (name: 'Ethernet', address: '192.168.1.20'),
          ]
        : await localAddresses();
    if (!mounted) return;
    setState(() {
      _sessionNow = session;
      _addresses = addresses;
    });
  }

  Future<void> _switch(bool on) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (on) {
        widget.settings.screenOn = true;
        await _control.start();
      } else {
        widget.settings.screenOn = false;
        await _control.stop();
      }
    } on Object catch (error) {
      if (on) widget.settings.screenOn = false;
      if (mounted) {
        showLastingProblem(
          context,
          on
              ? 'The USB screen could not be started'
              : 'The USB screen could not be stopped from starting at sign-in',
          help: '$error',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        unawaited(_look());
      }
    }
  }

  (String, ChipTone) _standing() {
    if (!widget.settings.screenOn) return ('Off', ChipTone.neutral);
    final status = _status;
    if (status == null) return ('Starting', ChipTone.neutral);
    return switch (status.state) {
      ScreenState.showing => ('Showing', ChipTone.ok),
      ScreenState.looking => ('No screen found', ChipTone.warn),
      ScreenState.problem => ('Problem', ChipTone.bad),
    };
  }

  /// The preview takes the shape of the screen that was found; until one
  /// is, the small screen's.
  double _aspect() {
    final width = _status?.width, height = _status?.height;
    return width == null || height == null || height == 0
        ? ScreenKind.small.width / ScreenKind.small.height
        : width / height;
  }

  String _detail() {
    if (!widget.settings.screenOn) {
      return 'Nothing is sent to any USB device while this is off.';
    }
    final status = _status;
    if (status == null) {
      return 'The screen part of Ember has not reported yet.';
    }
    return switch (status.state) {
      ScreenState.showing =>
        '${status.port == null || status.port == 'USB' ? 'Over USB' : 'On ${status.port}'}'
            '${status.model == null ? '' : ', a ${status.model} screen'}.',
      ScreenState.looking =>
        'Plug the screen into a USB port. Ember looks for it every ten '
            'seconds.',
      ScreenState.problem =>
        '${status.problem ?? 'The screen did not take the picture'}.',
    };
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.hub, widget.settings]),
    builder: (context, _) {
      final settings = widget.settings;
      final (label, tone) = _standing();
      final dark = FluentTheme.of(context).brightness == Brightness.dark;
      return PageFrame(
        title: 'USB screen',
        lead:
            'A small screen on a USB cable that shows this computer at a '
            'glance. It needs no video signal, so it keeps working while '
            'you are signed in from somewhere else.',
        children: [
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    StatusChip(
                      label,
                      key: const ValueKey('screen-standing'),
                      tone: tone,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _detail(),
                        key: const ValueKey('screen-detail'),
                        style: context.caption,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(color: context.stroke),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        // Only the picture follows the readings.
                        child: ValueListenableBuilder<Reading>(
                          valueListenable: widget.hub.readingNow,
                          builder: (context, reading, _) => PanelPreview(
                            key: const ValueKey('screen-preview'),
                            data: PanelData(
                              host: Platform.localHostname,
                              now: DateTime.now(),
                              reading: reading,
                              load: widget.hub.load,
                              session: _sessionNow,
                              addresses: _addresses,
                            ),
                            dark: dark,
                            aspect: _aspect(),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'What the screen shows, drawn here from the same numbers.',
                  textAlign: TextAlign.center,
                  style: context.caption.copyWith(color: context.text3),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Panel(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SettingRow(
                  title: 'Show on the USB screen',
                  description:
                      'Starts now and each time you sign in to Windows, '
                      'Remote Desktop included. It only reads; it changes no '
                      'fan, light or setting.',
                  control: ToggleSwitch(
                    key: const ValueKey('screen-on'),
                    checked: settings.screenOn,
                    onChanged: _busy ? null : _switch,
                  ),
                ),
                SettingRow(
                  title: 'Brightness',
                  description: '${_brightness ?? settings.screenBrightness} %',
                  control: SizedBox(
                    width: 240,
                    child: HandSlider(
                      key: const ValueKey('screen-brightness'),
                      value: _brightness ?? settings.screenBrightness,
                      min: 10,
                      max: 100,
                      unit: 'percent',
                      onChanged: (value) => setState(() => _brightness = value),
                      onChangeEnd: (value) {
                        settings.screenBrightness = value;
                        setState(() => _brightness = null);
                      },
                    ),
                  ),
                ),
                SettingRow(
                  title: 'Turn the picture round',
                  description:
                      'For a screen that stands with its cable on the other '
                      'side.',
                  last: true,
                  control: ToggleSwitch(
                    key: const ValueKey('screen-flip'),
                    checked: settings.screenFlipped,
                    onChanged: (value) => settings.screenFlipped = value,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const Notice(
            key: ValueKey('screen-about'),
            title: Text(
              'Ember draws for two of the USB screens sold as Turing Smart '
              'Screen, the 3.5-inch and the 5.2-inch, and talks to the screen '
              'itself: no program from the screen\'s maker is needed or used. '
              'Ember only ever writes to a USB device that names itself as '
              'one of these screens. This part has been tried against '
              'pretend screens, not yet a real one.',
            ),
            icon: AppIcons.info,
          ),
        ],
      );
    },
  );
}
