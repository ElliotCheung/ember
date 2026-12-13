import 'dart:typed_data';

import 'link.dart';
import 'png.dart';
import 'turing_usb.dart';

/// A pretend USB screen, for the demo and the tests: the 3.5-inch one, or
/// with [kind] the 5.2-inch one. It reads the bytes a real one is sent and
/// keeps the picture they add up to, so what Ember would have shown can be
/// looked at.
class SimScreen implements ScreenBus {
  final ScreenKind kind;

  /// Whether the screen is plugged in.
  bool attached;

  /// The newer model answers a hello; the first one stays silent.
  final bool answersHello;

  /// Refuse this many opens with flow control, as a screen that will not
  /// talk that way would.
  bool deafToFlow;

  SimScreen({
    this.kind = ScreenKind.small,
    this.attached = true,
    this.answersHello = true,
    this.deafToFlow = false,
  }) {
    if (kind == ScreenKind.large) {
      width = 720;
      height = 1280;
      upright = Uint8List(width * height * 4);
    }
  }

  /// The 5.2-inch screen's picture as it was sent: upright, 720 across.
  Uint8List upright = Uint8List(0);

  /// The picture on the glass, 5-6-5 colour, in the orientation asked for.
  Uint16List glass = Uint16List(320 * 480);
  int width = 320, height = 480;

  /// 0 and 1 are upright, 2 on its side, 3 on its side the other way round.
  int orientation = 0;
  bool lit = true;
  int brightness = 100;

  /// Every request received, in words.
  final log = <String>[];
  int received = 0, opens = 0;

  @override
  List<ScreenPort> ports() => [
    const ScreenPort('COM1', id: r'ACPI\PNP0501\0', label: 'Communications'),
    if (attached && kind == ScreenKind.small)
      const ScreenPort(
        'COM7',
        id: r'USB\VID_1A86&PID_5722\USB35INCHIPSV2',
        label: 'USB Serial Device (COM7)',
      ),
    // Another plain USB device, to be passed over.
    const ScreenPort(
      'USB',
      id: r'USB\VID_1CBE&PID_0088\6&1A2B3C&0&2',
      label: 'USB device',
      path: r'\\?\usb#vid_1cbe&pid_0088#other',
    ),
    if (attached && kind == ScreenKind.large)
      const ScreenPort(
        'USB',
        id: r'USB\VID_1CBE&PID_0050\6&1A2B3C&0&3',
        label: 'USB device',
        path: r'\\?\usb#vid_1cbe&pid_0050#pretend',
      ),
  ];

  @override
  ScreenLink open(ScreenPort port, {bool flow = true}) {
    if (!attached || port.kind != kind) {
      throw LinkException('Windows could not open ${port.name}');
    }
    opens++;
    return _SimWire(this, deaf: flow && deafToFlow && kind == ScreenKind.small);
  }

  /// What the 5.2-inch screen does with one write: a request block, and
  /// for a picture the PNG file right behind it.
  void _takeUsb(Uint8List bytes) {
    received += bytes.length;
    final head = readUsbRequest(bytes);
    if (head == null) {
      log.add('not a request');
      return;
    }
    _answers
      ..clear()
      ..addAll(Uint8List(512)..[1] = 0xc8);
    switch (head[0]) {
      case UsbRequest.sync:
        log.add('sync');
      case UsbRequest.brightness:
        brightness = (head[8] * 100 / 102).round();
        lit = brightness > 0;
        log.add('brightness $brightness');
      case UsbRequest.png:
        final size = ByteData.sublistView(head).getUint32(8);
        if (bytes.length != 512 + size) {
          log.add('a picture of the wrong length');
          return;
        }
        try {
          final picture = decodePng(Uint8List.sublistView(bytes, 512));
          if (picture.width != 720 || picture.height != 1280) {
            log.add('a ${picture.width} by ${picture.height} picture');
            return;
          }
          upright = picture.rgba;
          log.add('picture, $size bytes');
        } on FormatException catch (error) {
          log.add(error.message);
        }
      default:
        log.add('unknown ${head[0]}');
    }
  }

  final _pending = <int>[];
  final _answers = <int>[];
  int _pixelsLeft = 0, _x = 0, _y = 0, _ex = 0, _at = 0;
  bool _orienting = false;

  void _take(Uint8List bytes) {
    received += bytes.length;
    _pending.addAll(bytes);
    while (true) {
      if (_pixelsLeft > 0) {
        if (_pending.length < 2) return;
        final pairs = _pending.length ~/ 2 < _pixelsLeft
            ? _pending.length ~/ 2
            : _pixelsLeft;
        final rowWidth = _ex - _x + 1;
        for (var i = 0; i < pairs; i++) {
          final value = _pending[i * 2] | (_pending[i * 2 + 1] << 8);
          final px = _x + _at % rowWidth, py = _y + _at ~/ rowWidth;
          if (px < width && py < height) glass[py * width + px] = value;
          _at++;
        }
        _pending.removeRange(0, pairs * 2);
        _pixelsLeft -= pairs;
        continue;
      }
      if (_orienting) {
        if (_pending.length < 10) return;
        orientation = _pending[0] - 100;
        width = (_pending[1] << 8) | _pending[2];
        height = (_pending[3] << 8) | _pending[4];
        glass = Uint16List(width * height);
        _pending.removeRange(0, 10);
        _orienting = false;
        log.add('orientation $orientation, $width by $height');
        continue;
      }
      if (_pending.length < 6) return;
      final b = _pending.sublist(0, 6);
      _pending.removeRange(0, 6);
      final x = (b[0] << 2) | (b[1] >> 6);
      final y = ((b[1] & 63) << 4) | (b[2] >> 4);
      final ex = ((b[2] & 15) << 6) | (b[3] >> 2);
      final ey = ((b[3] & 3) << 8) | b[4];
      switch (b[5]) {
        case 69:
          log.add('hello');
          if (answersHello) _answers.addAll(List.filled(6, 1));
        case 108:
          lit = false;
          log.add('off');
        case 109:
          lit = true;
          log.add('on');
        case 110:
          brightness = ((255 - x) / 255 * 100).round();
          log.add('brightness $brightness');
        case 121:
          _orienting = true;
        case 197:
          _x = x;
          _y = y;
          _ex = ex;
          _at = 0;
          _pixelsLeft = (ex - x + 1) * (ey - y + 1);
          log.add('draw $x,$y to $ex,$ey');
        default:
          log.add('unknown ${b[5]}');
      }
    }
  }

  /// The picture as red, green, blue, alpha bytes; black when turned off.
  /// The 5.2-inch screen's is given lying on its side, 1280 across, as it
  /// looks with the cable to the left.
  Uint8List rgba() {
    if (kind == ScreenKind.large) {
      if (!lit) return Uint8List(upright.length);
      return quarterTurn(upright, 720, 1280, clockwise: false);
    }
    final out = Uint8List(glass.length * 4);
    for (var i = 0; i < glass.length; i++) {
      final v = lit ? glass[i] : 0;
      final r = v >> 11, g = (v >> 5) & 63, b = v & 31;
      out[i * 4] = (r << 3) | (r >> 2);
      out[i * 4 + 1] = (g << 2) | (g >> 4);
      out[i * 4 + 2] = (b << 3) | (b >> 2);
      out[i * 4 + 3] = 255;
    }
    return out;
  }
}

class _SimWire implements ScreenLink {
  final SimScreen screen;
  final bool deaf;
  bool _open = true;
  _SimWire(this.screen, {required this.deaf});

  void _check() {
    if (!_open || !screen.attached) {
      throw const LinkException('The screen stopped answering');
    }
    if (deaf) throw const LinkException('The screen did not take the data');
  }

  @override
  void write(Uint8List bytes) {
    _check();
    screen.kind == ScreenKind.large
        ? screen._takeUsb(bytes)
        : screen._take(bytes);
  }

  @override
  Uint8List read(int count, Duration timeout) {
    _check();
    final take = count < screen._answers.length
        ? count
        : screen._answers.length;
    final out = Uint8List.fromList(screen._answers.sublist(0, take));
    screen._answers.removeRange(0, take);
    return out;
  }

  @override
  void clearInput() => screen._answers.clear();

  @override
  void close() => _open = false;
}
