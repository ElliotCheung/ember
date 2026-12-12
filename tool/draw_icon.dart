// Ember icon: a flame round a glowing coal.
// Drawn the way a marker would put it on a clay tile: plain shapes and a
// few lines, steady but not ruled, that swell a little and start and end
// lightly. The hand is seeded, so every run draws the same icon. Each size
// is drawn from the same 256-unit geometry, with a heavier line and less
// detail when small.
//
// Usage, from the repository root (it draws with Flutter's own canvas, so it runs
// through the test runner and needs nothing else installed):
//
//   flutter test tool/draw_icon.dart
//
// It writes windows/runner/resources/app_icon.ico, the mark the sidebar
// shows (images/mark.png), the one the installer shows (installer/mark.png)
// and, for a look at each size,
// build/icon/icon_<size>.png.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:ember/ui/hand.dart';
import 'package:flutter_test/flutter_test.dart';

const _ground = Color(0xFFC96A4B);
const _paper = Color(0xFFFFFDFA);
const _ochre = Color(0xFFE3B657);

/// Every size Windows asks for at 100–200% scale.
const _sizes = [16, 20, 24, 30, 32, 36, 40, 48, 60, 64, 72, 80, 96, 128, 256];

Paint _fill(Color color) => Paint()..color = color;

/// The tile every stroke sits on.
void _tile(Canvas canvas, Hand hand, double s) {
  final tile = Path()
    ..addRRect(RRect.fromLTRBR(10, 10, 246, 246, const Radius.circular(60)));
  final cut = hand.shape(tile);
  canvas.drawPath(cut, _fill(_ground));
}

void _draw(Canvas canvas, int size) {
  final s = size / 256.0;
  canvas.scale(s);
  final hand = Hand(7, 1.6);
  // The marker never thins below a pixel and a half.
  final pen = math.max(15.0, 1.5 / s);
  _tile(canvas, hand, s);

  // A flame in one stroke, from its tip round the bowl and back.
  final flame = Path()
    ..moveTo(134, 40)
    ..cubicTo(142, 84, 194, 106, 194, 156)
    ..cubicTo(194, 194, 164, 218, 128, 218)
    ..cubicTo(92, 218, 62, 194, 62, 156)
    ..cubicTo(62, 122, 88, 108, 102, 82)
    ..cubicTo(110, 68, 120, 54, 134, 40)
    ..close();
  // The coal at its heart.
  Path coal(double grow) => Path()
    ..moveTo(128, 122 - grow)
    ..cubicTo(134, 144, 158 + grow, 152, 158 + grow, 174)
    ..cubicTo(158 + grow, 192 + grow, 144, 202 + grow, 128, 202 + grow)
    ..cubicTo(112, 202 + grow, 98 - grow, 192 + grow, 98 - grow, 174)
    ..cubicTo(98 - grow, 158, 118, 146, 128, 122 - grow)
    ..close();
  final paper = _fill(_paper);
  final ochre = _fill(_ochre);

  // Large: the flame as a line round an ochre coal. Small: the line would
  // close up, so the flame is cut out of paper and the coal sits on it.
  if (size >= 48) {
    canvas.drawPath(hand.line(flame, pen, from: 0.02, taper: 0.15), paper);
    canvas.drawPath(hand.shape(coal(0)), ochre);
  } else {
    canvas.drawPath(hand.shape(flame), paper);
    canvas.drawPath(hand.shape(coal(size > 24 ? 4 : 10)), ochre);
  }
}

Future<Uint8List> _png(int size) async {
  final recorder = PictureRecorder();
  _draw(Canvas(recorder), size);
  final image = await recorder.endRecording().toImage(size, size);
  final bytes = await image.toByteData(format: ImageByteFormat.png);
  image.dispose();
  return bytes!.buffer.asUint8List();
}

/// ICO container with PNG-compressed images (Windows Vista and later).
Uint8List _ico(List<Uint8List> images) {
  final header = ByteData(6 + 16 * images.length)
    ..setUint16(2, 1, Endian.little)
    ..setUint16(4, images.length, Endian.little);
  var offset = header.lengthInBytes;
  for (var i = 0; i < images.length; i++) {
    final entry = 6 + 16 * i;
    final dim = _sizes[i] >= 256 ? 0 : _sizes[i];
    header
      ..setUint8(entry, dim)
      ..setUint8(entry + 1, dim)
      ..setUint16(entry + 4, 1, Endian.little)
      ..setUint16(entry + 6, 32, Endian.little)
      ..setUint32(entry + 8, images[i].length, Endian.little)
      ..setUint32(entry + 12, offset, Endian.little);
    offset += images[i].length;
  }
  final out = BytesBuilder()..add(header.buffer.asUint8List());
  images.forEach(out.add);
  return out.toBytes();
}

void main() {
  test('draw the icon', () async {
    final previews = Directory('build/icon')..createSync(recursive: true);
    final images = <Uint8List>[];
    for (final size in _sizes) {
      final png = await _png(size);
      File('${previews.path}/icon_$size.png').writeAsBytesSync(png);
      images.add(png);
    }
    File('images/mark.png')
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(await _png(96));
    // The corner of the installer's pages, large enough for a 250 % screen.
    File('installer/mark.png')
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(await _png(160));
    final ico = File('windows/runner/resources/app_icon.ico')
      ..writeAsBytesSync(_ico(images));
    // ignore: avoid_print
    print(
      'ICO: ${ico.path} (${ico.lengthSync()} bytes, ${_sizes.length} sizes)',
    );
  });
}
