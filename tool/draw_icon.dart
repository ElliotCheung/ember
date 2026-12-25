// Ember icon: a coal, and the flame it gives as one open pen line.
// Drawn as Palimpsest's and Platen's are: one clay shape and one pen line on
// a pale tile. The hand cuts the clay and runs a felt pen over it: plain
// shapes and a line, steady but not ruled, that swells a little and starts
// and ends lightly. It is seeded, so every run draws the same icon. Each
// size is drawn from the same 256-unit geometry, with a heavier line
// when small.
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

import 'package:ember/ui/theme.dart';
import 'package:flutter_test/flutter_test.dart';

const _tileColor = Color(0xFFF4F2EC);
const _clay = Color(0xFFD98466);
const _ink = Color(0xFF1F1E1B);

/// Every size Windows asks for at 100–200% scale.
const _sizes = [16, 20, 24, 30, 32, 36, 40, 48, 60, 64, 72, 80, 96, 128, 256];

Paint _fill(Color color) => Paint()..color = color;

/// The tile every stroke sits on: pale, so the clay shape and the pen line
/// are the whole picture.
void _tile(Canvas canvas, Hand hand) {
  final tile = Path()
    ..addRRect(RRect.fromLTRBR(10, 10, 246, 246, const Radius.circular(60)));
  canvas.drawPath(hand.shape(tile), _fill(_tileColor));
}

void _draw(Canvas canvas, int size) {
  final s = size / 256.0;
  canvas.scale(s);
  final hand = Hand(7, 1.6);
  // The pen never thins below a pixel and a half.
  final pen = math.max(11.0, 1.5 / s);
  _tile(canvas, hand);

  final coal = Path()
    ..addOval(Rect.fromCircle(center: const Offset(108, 162), radius: 49));
  canvas.drawPath(hand.shape(coal), _fill(_clay));

  // Up through the coal to the tip, and down the far side, left open.
  final flame = Path()
    ..moveTo(116, 214)
    ..cubicTo(80, 192, 76, 148, 106, 118)
    ..cubicTo(126, 94, 140, 74, 138, 40)
    ..cubicTo(156, 78, 198, 108, 198, 156)
    ..cubicTo(198, 184, 184, 204, 162, 214);
  canvas.drawPath(hand.line(flame, pen, taper: 0.25), _fill(_ink));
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
