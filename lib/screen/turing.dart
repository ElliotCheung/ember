import 'dart:typed_data';

import 'link.dart';
import 'turing_usb.dart';

/// The small screen's picture: the screen lying on its side, 480 across
/// and 320 down.
const panelWidth = 480, panelHeight = 320;

/// One screen on an open wire, whichever kind it is.
abstract class ScreenDriver {
  /// The size of the picture it takes, lying on its side.
  int get width;
  int get height;

  /// Greets the screen and answers which model it is.
  String hello();
  void on();

  /// Turns the screen dark.
  void off();

  /// The backlight, from 0 (dark) to 100.
  void brightness(int percent);

  /// Shows [rgba] ([width] by [height], four bytes a pixel), the cable to
  /// the left or, [flipped], to the right. Answers how many bytes it took.
  int show(Uint8List rgba, {required bool flipped});
}

/// The requests of the 3.5-inch USB screens sold as "Turing Smart Screen"
/// and "USB Monitor": a serial port at 115200 baud, six bytes a request.
/// The numbers and the byte layout are those the open-source
/// turing-smart-screen-python project found for what it calls revision A;
/// nothing of that project's code is used here.
abstract final class Request {
  static const hello = 69;
  static const screenOff = 108;
  static const screenOn = 109;
  static const brightness = 110;
  static const orientation = 121;
  static const bitmap = 197;
}

/// One request: four ten-bit numbers packed into five bytes, then which
/// request it is.
Uint8List request(int which, [int x = 0, int y = 0, int ex = 0, int ey = 0]) =>
    Uint8List.fromList([
      (x >> 2) & 0xff,
      (((x & 3) << 6) + (y >> 4)) & 0xff,
      (((y & 15) << 4) + (ex >> 6)) & 0xff,
      (((ex & 63) << 2) + (ey >> 8)) & 0xff,
      ey & 0xff,
      which,
    ]);

/// One of these screens, on an open wire.
class TuringScreen implements ScreenDriver {
  final ScreenLink link;
  TuringScreen(this.link);

  @override
  int get width => panelWidth;
  @override
  int get height => panelHeight;

  Uint16List? _shown;
  bool? _flipped;

  /// Sends only the parts of the picture that changed since the last one.
  @override
  int show(Uint8List rgba, {required bool flipped}) {
    if (_flipped != flipped) {
      landscape(flipped: flipped);
      _flipped = flipped;
      _shown = null;
    }
    var sent = 0;
    final next = to565(rgba);
    for (final patch in changed(_shown, next)) {
      draw(patch.x, patch.y, patch.width, patch.height, cut(next, patch));
      sent += 6 + patch.width * patch.height * 2;
    }
    _shown = next;
    return sent;
  }

  /// Says hello and answers which model this is. The first screens of this
  /// kind do not answer at all, so silence is an answer too. The larger
  /// models are refused: Ember's picture is drawn for 480 by 320.
  @override
  String hello() {
    link.clearInput();
    link.write(Uint8List.fromList(List.filled(6, Request.hello)));
    final answer = link.read(6, const Duration(seconds: 1));
    link.clearInput();
    bool all(int byte) => answer.length == 6 && answer.every((b) => b == byte);
    if (all(1)) return 'USB Monitor 3.5';
    if (all(2) || all(3)) {
      throw LinkException(
        'This is the ${all(2) ? 5 : 7}-inch model of the screen. Ember '
        'draws for the 3.5-inch one',
      );
    }
    return 'Turing 3.5';
  }

  @override
  void on() => link.write(request(Request.screenOn));
  @override
  void off() => link.write(request(Request.screenOff));

  /// The backlight, from 0 (dark) to 100. The screen counts the other way:
  /// 0 is its brightest and 255 its darkest.
  @override
  void brightness(int percent) {
    final level = (255 - percent.clamp(0, 100) / 100 * 255).truncate();
    link.write(request(Request.brightness, level));
  }

  /// Lays the picture on its side, the cable to the left or, [flipped], to
  /// the right. The screen is told the width and height that follow.
  void landscape({required bool flipped}) {
    link.write(
      Uint8List(16)
        ..[5] = Request.orientation
        ..[6] = (flipped ? 3 : 2) + 100
        ..[7] = panelWidth >> 8
        ..[8] = panelWidth & 0xff
        ..[9] = panelHeight >> 8
        ..[10] = panelHeight & 0xff,
    );
  }

  /// Draws [pixels] (5-6-5 colour, row after row) into the rectangle whose
  /// top left corner is at [x], [y].
  void draw(int x, int y, int width, int height, Uint16List pixels) {
    assert(pixels.length == width * height);
    link.write(request(Request.bitmap, x, y, x + width - 1, y + height - 1));
    // Low byte first, in pieces of eight screen rows' worth.
    final bytes = ByteData(pixels.length * 2);
    for (var i = 0; i < pixels.length; i++) {
      bytes.setUint16(i * 2, pixels[i], Endian.little);
    }
    final all = bytes.buffer.asUint8List();
    const piece = panelWidth * 8;
    for (var at = 0; at < all.length; at += piece) {
      final end = at + piece < all.length ? at + piece : all.length;
      link.write(Uint8List.sublistView(all, at, end));
    }
  }
}

/// A picture as red, green, blue, alpha bytes, in the screen's 5-6-5 colour.
Uint16List to565(Uint8List rgba) {
  final out = Uint16List(rgba.length ~/ 4);
  for (var i = 0, p = 0; i < out.length; i++, p += 4) {
    out[i] =
        ((rgba[p] >> 3) << 11) | ((rgba[p + 1] >> 2) << 5) | (rgba[p + 2] >> 3);
  }
  return out;
}

typedef Patch = ({int x, int y, int width, int height});

/// Where [next] differs from [shown], as a few rectangles: the picture is
/// cut into small squares, and changed squares that touch are joined. With
/// nothing shown yet, that is the whole picture.
List<Patch> changed(Uint16List? shown, Uint16List next) {
  if (shown == null || shown.length != next.length) {
    return const [(x: 0, y: 0, width: panelWidth, height: panelHeight)];
  }
  const tile = 20;
  const across = panelWidth ~/ tile, down = panelHeight ~/ tile;
  final out = <Patch>[];
  // The runs of changed squares in the row above, by where they start, so
  // that a run with the same reach just grows downwards.
  var above = <(int, int), int>{};
  for (var row = 0; row < down; row++) {
    final dirty = List.filled(across, false);
    for (var y = row * tile; y < (row + 1) * tile; y++) {
      final line = y * panelWidth;
      for (var column = 0; column < across; column++) {
        if (dirty[column]) continue;
        final from = line + column * tile;
        for (var i = from; i < from + tile; i++) {
          if (shown[i] != next[i]) {
            dirty[column] = true;
            break;
          }
        }
      }
    }
    final here = <(int, int), int>{};
    for (var column = 0; column < across; column++) {
      if (!dirty[column]) continue;
      final start = column;
      while (column + 1 < across && dirty[column + 1]) {
        column++;
      }
      final run = (start, column);
      final grows = above[run];
      if (grows != null) {
        final old = out[grows];
        out[grows] = (
          x: old.x,
          y: old.y,
          width: old.width,
          height: old.height + tile,
        );
        here[run] = grows;
      } else {
        here[run] = out.length;
        out.add((
          x: start * tile,
          y: row * tile,
          width: (column - start + 1) * tile,
          height: tile,
        ));
      }
    }
    above = here;
  }
  return out;
}

/// The pixels of [picture] inside [patch].
Uint16List cut(Uint16List picture, Patch patch) {
  final out = Uint16List(patch.width * patch.height);
  for (var row = 0; row < patch.height; row++) {
    final from = (patch.y + row) * panelWidth + patch.x;
    out.setRange(row * patch.width, (row + 1) * patch.width, picture, from);
  }
  return out;
}

enum ScreenState { showing, looking, problem }

/// How the screen stands after a picture was sent, or could not be.
class ScreenStatus {
  final ScreenState state;
  final String? port, model, problem;

  /// Bytes sent for the last picture.
  final int sent;

  /// The size of picture the screen that was found takes.
  final int? width, height;
  const ScreenStatus(
    this.state, {
    this.port,
    this.model,
    this.problem,
    this.sent = 0,
    this.width,
    this.height,
  });

  Map<String, Object?> toJson() => {
    'state': state.name,
    'port': ?port,
    'model': ?model,
    'problem': ?problem,
    'sent': sent,
    'width': ?width,
    'height': ?height,
  };

  factory ScreenStatus.fromJson(Map<Object?, Object?> json) => ScreenStatus(
    ScreenState.values.firstWhere(
      (s) => s.name == json['state'],
      orElse: () => ScreenState.problem,
    ),
    port: json['port'] as String?,
    model: json['model'] as String?,
    problem: json['problem'] as String?,
    sent: json['sent'] is int ? json['sent'] as int : 0,
    width: json['width'] is int ? json['width'] as int : null,
    height: json['height'] is int ? json['height'] as int : null,
  );
}

/// Keeps one screen showing the latest picture: finds it, greets it, sends
/// what changed, and starts over when the wire fails, as it does when the
/// cable is pulled.
class ScreenFeed {
  final ScreenBus bus;
  ScreenFeed(this.bus);

  ScreenLink? _link;
  ScreenDriver? _screen;
  ScreenPort? _port;
  String? _model;
  int? _brightness;

  /// The maker's program opens the small screens with flow control. If a
  /// screen will not talk that way, the next try goes without.
  bool _flow = true;

  /// Finds the screen and greets it, unless that is done already. Once there
  /// is one the answer names the size it takes, so a picture is only made
  /// when there is something to show it on. How often to look is up to the
  /// caller.
  ScreenStatus look() {
    if (_link == null) {
      final ScreenPort port;
      try {
        final found = bus.ports().where((p) => p.isScreen);
        if (found.isEmpty) return const ScreenStatus(ScreenState.looking);
        port = found.first;
      } on LinkException catch (error) {
        return ScreenStatus(ScreenState.problem, problem: '$error');
      }
      try {
        final link = _link = bus.open(port, flow: _flow);
        final screen = _screen = switch (port.kind!) {
          ScreenKind.small => TuringScreen(link),
          ScreenKind.large => TuringUsbScreen(link),
        };
        _port = port;
        _model = screen.hello();
        screen.on();
      } on LinkException catch (error) {
        _drop();
        _flow = !_flow;
        return ScreenStatus(
          ScreenState.problem,
          port: port.name,
          problem: '$error',
        );
      }
    }
    final screen = _screen!;
    return ScreenStatus(
      ScreenState.looking,
      port: _port?.name,
      model: _model,
      width: screen.width,
      height: screen.height,
    );
  }

  /// Shows [rgba], a picture [width] by [height]. When the screen found
  /// takes another size, nothing is sent and the answer names the size to
  /// draw for.
  ScreenStatus show(
    Uint8List rgba, {
    int width = panelWidth,
    int height = panelHeight,
    int brightness = 60,
    bool flipped = false,
  }) {
    assert(rgba.length == width * height * 4);
    final found = look();
    final screen = _screen;
    if (screen == null || screen.width != width || screen.height != height) {
      return found;
    }
    final int sent;
    try {
      if (_brightness != brightness) {
        screen.brightness(brightness);
        _brightness = brightness;
      }
      sent = screen.show(rgba, flipped: flipped);
    } on LinkException catch (error) {
      final port = _port?.name;
      _drop();
      return ScreenStatus(ScreenState.problem, port: port, problem: '$error');
    }
    return ScreenStatus(
      ScreenState.showing,
      port: _port?.name,
      model: _model,
      sent: sent,
      width: width,
      height: height,
    );
  }

  void _drop() {
    try {
      _link?.close();
    } on LinkException {
      // Already gone.
    }
    _link = null;
    _screen = null;
    _brightness = null;
  }

  /// Turns the screen dark and lets go of it, so it never goes on showing
  /// numbers that are no longer true.
  void close() {
    try {
      _screen?.off();
    } on LinkException {
      // The cable is out; there is nothing to turn off.
    }
    _drop();
  }
}
