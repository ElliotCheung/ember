import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:fluent_ui/fluent_ui.dart' show ThemeMode;
import 'package:flutter/foundation.dart';

import '../app_settings.dart';
import '../hw/cooling.dart';
import '../hw/monitor.dart';
import '../hw/raw.dart';
import '../ui/screen_panel.dart';
import 'output.dart';
import 'turing.dart';

Map<String, dynamic> _session(RawHw hw, void _) {
  try {
    return hw.session();
  } on HwException {
    return const {};
  }
}

EcKind _fansReadable(RawHw hw, void _) {
  try {
    final cooling = readCooling(hw, null);
    return cooling.driverPresent && cooling.elevated
        ? cooling.ec
        : EcKind.unknown;
  } on Object {
    return EcKind.unknown;
  }
}

/// This computer's addresses on its networks, Tailscale's first: what to
/// type to reach it from somewhere else.
Future<List<({String name, String address})>> localAddresses() async {
  final found = <({String name, String address})>[];
  try {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
    );
    for (final interface in interfaces) {
      if (interface.name.startsWith('vEthernet')) continue;
      for (final address in interface.addresses) {
        if (address.isLoopback || address.isLinkLocal) continue;
        found.add((
          name: addressLabel(interface.name, address.address),
          address: address.address,
        ));
      }
    }
  } on Object {
    // No list of networks: the picture says there is no address.
  }
  int rank(({String name, String address}) a) => a.name == 'Tailscale' ? 0 : 1;
  return found..sort((a, b) => rank(a).compareTo(rank(b)));
}

/// Where the screen program leaves word of how it is doing, for the
/// window to show: `screen-status.json` beside the settings.
String? get screenStatusPath {
  final settings = AppSettings.defaultPath;
  return settings == null
      ? null
      : '${File(settings).parent.path}\\screen-status.json';
}

/// The last word from the screen program, or null when there is none or
/// it is older than [fresh]: the program is not running.
ScreenStatus? readScreenStatus(
  String path, {
  Duration fresh = const Duration(seconds: 15),
  DateTime? now,
}) {
  try {
    return _status(File(path).readAsStringSync(), fresh, now);
  } on Object {
    return null;
  }
}

/// [readScreenStatus] without making the caller wait for the disk: what
/// the window uses.
Future<ScreenStatus?> readScreenStatusLater(
  String path, {
  Duration fresh = const Duration(seconds: 15),
  DateTime? now,
}) async {
  try {
    return _status(await File(path).readAsString(), fresh, now);
  } on Object {
    return null;
  }
}

ScreenStatus? _status(String text, Duration fresh, DateTime? now) {
  final json = jsonDecode(text);
  if (json is! Map) return null;
  final at = DateTime.tryParse('${json['at']}');
  if (at == null) return null;
  if ((now ?? DateTime.now()).difference(at).abs() > fresh) return null;
  return ScreenStatus.fromJson(json);
}

/// The part of Ember that keeps the USB screen showing this computer's
/// numbers. It runs as the signed-in person, with no window, and only
/// reads: it never changes a fan, a light or a setting.
///
/// While there is no screen it only looks for one: nothing is read from the
/// computer and no picture is drawn.
class ScreenRunner {
  final Backend backend;
  final ScreenOutput output;

  /// Read again before every picture, so the switch in the window takes
  /// effect within seconds.
  final AppSettings Function() settings;
  final String? statusPath;
  final String host;
  final bool Function() systemDark;
  final Future<List<({String name, String address})>> Function() addresses;
  final DateTime Function() clock;

  ScreenRunner({
    required this.backend,
    required this.output,
    required this.settings,
    required this.host,
    this.statusPath,
    bool Function()? systemDark,
    Future<List<({String name, String address})>> Function()? addresses,
    DateTime Function()? clock,
  }) : systemDark =
           systemDark ??
           (() =>
               ui.PlatformDispatcher.instance.platformBrightness ==
               ui.Brightness.dark),
       addresses = addresses ?? localAddresses,
       clock = clock ?? DateTime.now;

  /// How long one question to the computer may take.
  static const patience = Duration(seconds: 8);

  EcKind? _ec;
  final _load = <double>[];
  var _addresses = const <({String name, String address})>[];
  int _ticks = 0;
  ScreenStatus? last;

  /// The size drawn for: the small screen's until a larger one is found.
  int _width = panelWidth, _height = panelHeight;

  /// The picture last drawn, for the tests.
  PanelData? shown;

  /// A screen is there and took the last picture.
  bool _found = false;

  /// How long from one step to the next: a picture every two seconds while
  /// a screen shows them, a look every ten while there is none, and a
  /// little sooner after a screen that is there would not talk.
  Duration get pace => _found
      ? const Duration(seconds: 2)
      : last?.state == ScreenState.problem
      ? const Duration(seconds: 6)
      : const Duration(seconds: 10);

  /// Draws and sends one picture, or looks for a screen to send one to.
  /// False once the screen has been switched off in the window: the screen
  /// is dark and this program should end.
  Future<bool> tick() async {
    final now = settings();
    // Only a file that was read and says off ends the screen. One that
    // could not be read just now says nothing: go on as before.
    if (!now.screenOn && now.readOk) {
      await output.close();
      _report(null);
      return false;
    }
    if (!_found) {
      ScreenStatus found;
      try {
        found = await output.look();
      } on Object catch (error) {
        found = ScreenStatus(ScreenState.problem, problem: '$error');
      }
      final width = found.width, height = found.height;
      if (width == null || height == null) {
        // The load's last two minutes are not known when one is found.
        _load.clear();
        _report(last = found);
        return true;
      }
      // Drawn at the size this screen takes, starting at once.
      _width = width;
      _height = height;
    }
    ScreenStatus status;
    try {
      // Each with a time to answer in: a call that hangs costs one picture,
      // not the screen.
      final EcKind ec =
          _ec ?? await backend.run(_fansReadable, null, timeout: patience);
      _ec = ec;
      final reading = await backend.run(readMonitor, ec, timeout: patience);
      final cpu = reading.cpuLoad;
      if (cpu != null) {
        if (_load.length >= 60) _load.removeAt(0);
        _load.add(cpu);
      }
      if (_ticks++ % 15 == 0) _addresses = await addresses();
      final data = shown = PanelData(
        host: host,
        now: clock(),
        reading: reading,
        load: List.of(_load),
        session: await backend.run(_session, null, timeout: patience),
        addresses: _addresses,
      );
      final dark = switch (now.theme) {
        ThemeMode.dark => true,
        ThemeMode.light => false,
        ThemeMode.system => systemDark(),
      };
      status = await output.show(
        await renderPanel(data, dark: dark, width: _width, height: _height),
        width: _width,
        height: _height,
        brightness: now.screenBrightness,
        flipped: now.screenFlipped,
      );
      _found = status.state == ScreenState.showing;
    } on Object catch (error) {
      status = ScreenStatus(ScreenState.problem, problem: '$error');
    }
    _report(last = status);
    return true;
  }

  /// Takes the status file away, because this program is ending: the window
  /// then knows at once that nobody is drawing.
  void leave() {
    _report(null);
    _left = true;
  }

  bool _left = false;

  /// The window takes a status older than fifteen seconds for a program
  /// that is not running, so one that has not changed is written again
  /// after this long, and no sooner.
  static const _again = Duration(seconds: 8);
  String? _written;
  final _sinceWritten = Stopwatch();

  void _report(ScreenStatus? status) {
    final path = statusPath;
    if (path == null || _left) return;
    try {
      final file = File(path);
      if (status == null) {
        _written = null;
        if (file.existsSync()) file.deleteSync();
        return;
      }
      // How many bytes the last picture took changes every time and is not
      // news.
      final standing = jsonEncode(status.toJson()..remove('sent'));
      if (standing == _written && _sinceWritten.elapsed < _again) return;
      // Whole or not at all: the window reads this file as it is written.
      // It is worth nothing after a power cut, so the disk is not hurried.
      writeFileWhole(
        path,
        jsonEncode({
          ...status.toJson(),
          'at': DateTime.now().toIso8601String(),
        }),
        flush: false,
      );
      _written = standing;
      _sinceWritten
        ..reset()
        ..start();
    } on Object {
      // The window then says the screen program is not running; the screen
      // itself is unaffected.
    }
  }

  /// Runs until the screen is switched off, one step every [pace] and never
  /// two at once. With [stopAfter], ends after that many.
  Future<void> run({int? stopAfter}) async {
    var done = 0;
    while (true) {
      final started = DateTime.now();
      if (!await tick()) return;
      if (stopAfter != null && ++done >= stopAfter) return;
      final spent = DateTime.now().difference(started);
      if (spent < pace) await Future<void>.delayed(pace - spent);
    }
  }
}

/// Writes a picture of red, green, blue, alpha bytes as a PNG file.
Future<void> writePng(
  Uint8List rgba,
  int width,
  int height,
  String path,
) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(rgba);
  final descriptor = ui.ImageDescriptor.raw(
    buffer,
    width: width,
    height: height,
    pixelFormat: ui.PixelFormat.rgba8888,
  );
  final codec = await descriptor.instantiateCodec();
  final frame = await codec.getNextFrame();
  final png = await frame.image.toByteData(format: ui.ImageByteFormat.png);
  frame.image.dispose();
  codec.dispose();
  descriptor.dispose();
  buffer.dispose();
  File(path).writeAsBytesSync(png!.buffer.asUint8List());
}
