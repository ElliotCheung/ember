import 'dart:typed_data';

import 'des.dart';
import 'link.dart';
import 'png.dart';
import 'turing.dart';

/// The requests of the 5.2-inch "Turing Smart Screen", which is a plain
/// USB device with one pipe in and one out, not a serial port.
///
/// Every request is a block of 512 bytes: a 500-byte head (which request,
/// two fixed bytes, the time of day, then the request's own numbers) run
/// through DES with a fixed key, and two fixed bytes at the very end. A
/// picture is a whole PNG file sent right behind its request. The screen
/// answers each request with a short block.
///
/// These facts are those the open-source turing-smart-screen-python
/// project found for what it calls the "Turing USB" models; nothing of
/// that project's code is used here.
abstract final class UsbRequest {
  static const sync = 10;
  static const brightness = 14;
  static const png = 102;
}

/// The key every one of these screens shares, which is also where the
/// chaining starts.
const _key = [0x73, 0x6c, 0x76, 0x33, 0x74, 0x75, 0x7a, 0x78];
final _des = Des(_key);

/// One request block. [numbers] start at the ninth byte of the head.
Uint8List usbRequest(
  int which, {
  List<int> numbers = const [],
  required DateTime now,
}) {
  final head = Uint8List(500)
    ..[0] = which
    ..[2] = 0x1a
    ..[3] = 0x6d
    ..setRange(8, 8 + numbers.length, numbers);
  final midnight = DateTime(now.year, now.month, now.day);
  ByteData.sublistView(
    head,
  ).setUint32(4, now.difference(midnight).inMilliseconds, Endian.little);
  return Uint8List(512)
    ..setRange(0, 504, _des.encryptCbc(head, _key))
    ..[510] = 161
    ..[511] = 26;
}

/// Reads a request block back into its head: the pretend screen's side.
Uint8List? readUsbRequest(Uint8List block) {
  if (block.length < 512 || block[510] != 161 || block[511] != 26) return null;
  final head = _des.decryptCbc(Uint8List.sublistView(block, 0, 504), _key);
  return head[2] == 0x1a && head[3] == 0x6d ? head : null;
}

/// [rgba], [width] by [height], turned a quarter turn: clockwise, or the
/// other way round. The result is [height] wide and [width] tall.
Uint8List quarterTurn(
  Uint8List rgba,
  int width,
  int height, {
  required bool clockwise,
}) {
  final from = Uint32List.sublistView(rgba);
  final out = Uint32List(width * height);
  for (var y = 0; y < width; y++) {
    final row = y * height;
    for (var x = 0; x < height; x++) {
      out[row + x] = clockwise
          ? from[(height - 1 - x) * width + y]
          : from[x * width + (width - 1 - y)];
    }
  }
  return out.buffer.asUint8List();
}

/// One 5.2-inch screen, on an open wire.
class TuringUsbScreen implements ScreenDriver {
  final ScreenLink link;
  final DateTime Function() clock;
  TuringUsbScreen(this.link, {DateTime Function()? clock})
    : clock = clock ?? DateTime.now;

  @override
  int get width => ScreenKind.large.width;
  @override
  int get height => ScreenKind.large.height;

  /// The most one picture may weigh. The screen stops answering past
  /// about a megabyte.
  static const limit = 1000000;

  Uint8List? _shown;
  bool? _flipped;

  /// Sends [bytes] and waits for the screen's short answer. The answer's
  /// content is not relied on; only a wire that cannot be written to
  /// counts as a failure.
  void _ask(Uint8List bytes) {
    link.write(bytes);
    link.read(512, const Duration(seconds: 2));
  }

  @override
  String hello() {
    link.clearInput();
    _ask(usbRequest(UsbRequest.sync, now: clock()));
    return 'Turing 5.2';
  }

  /// This screen has no request for on and off; its backlight is all
  /// there is, and [brightness] sets that.
  @override
  void on() {}

  @override
  void off() {
    _send(Uint8List(width * height * 4), flipped: false);
    brightness(0);
    _shown = null;
  }

  /// The screen counts its backlight from 0 to 102.
  @override
  void brightness(int percent) => _ask(
    usbRequest(
      UsbRequest.brightness,
      numbers: [percent.clamp(0, 100) * 102 ~/ 100],
      now: clock(),
    ),
  );

  /// Sends the whole picture, unless it is the one already showing: this
  /// screen has no way to be sent a part.
  @override
  int show(Uint8List rgba, {required bool flipped}) {
    final shown = _shown;
    if (shown != null && _flipped == flipped && _same(shown, rgba)) return 0;
    final sent = _send(rgba, flipped: flipped);
    _shown = Uint8List.fromList(rgba);
    _flipped = flipped;
    return sent;
  }

  static bool _same(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    final x = Uint32List.sublistView(a), y = Uint32List.sublistView(b);
    for (var i = 0; i < x.length; i++) {
      if (x[i] != y[i]) return false;
    }
    return true;
  }

  int _send(Uint8List rgba, {required bool flipped}) {
    // The screen itself stands upright, 720 across; lying on its side it
    // is sent the picture turned a quarter turn.
    final upright = quarterTurn(rgba, width, height, clockwise: !flipped);
    for (var i = 3; i < upright.length; i += 4) {
      upright[i] = 255;
    }
    var png = encodePng(upright, height, width);
    if (png.length > limit) {
      // Coarser colours pack smaller; the drawing stays readable.
      for (var i = 0; i < upright.length; i++) {
        if (i % 4 != 3) upright[i] &= 0xe0;
      }
      png = encodePng(upright, height, width, level: 9);
      if (png.length > limit) {
        throw const LinkException('The picture is too large for this screen');
      }
    }
    final size = ByteData(4)..setUint32(0, png.length);
    final request = usbRequest(
      UsbRequest.png,
      numbers: size.buffer.asUint8List(),
      now: clock(),
    );
    _ask(
      Uint8List(request.length + png.length)
        ..setRange(0, request.length, request)
        ..setRange(request.length, request.length + png.length, png),
    );
    return request.length + png.length;
  }
}
