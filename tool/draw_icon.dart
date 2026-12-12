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
// shows (images/mark.png) and, for a look at each size,
// build/icon/icon_<size>.png.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

const _ground = Color(0xFFC96A4B);
const _paper = Color(0xFFFFFDFA);
const _ochre = Color(0xFFE3B657);

/// Every size Windows asks for at 100–200% scale.
const _sizes = [16, 20, 24, 30, 32, 36, 40, 48, 60, 64, 72, 80, 96, 128, 256];

Paint _fill(Color color) => Paint()..color = color;

/// A steady hand with a marker: turns exact outlines into drawn ones.
/// Seeded, so the same icon comes out every time.
class _Hand {
  _Hand(int seed, this.shake) : _random = math.Random(seed);

  final math.Random _random;

  /// How far the hand strays from the line it means to draw, in canvas
  /// units.
  final double shake;

  /// Slow sway in [-1, 1] over t in [0, 1]: two long waves with random
  /// phases, in whole cycles so a closed outline meets itself. A short
  /// stroke has no room to wander, so it sways less.
  double Function(double) _sway(double length) {
    final room = math.min(1.0, length / 220);
    final waves = [
      for (final (reach, weight) in const [(260.0, 1.0), (110.0, 0.35)])
        (
          math.max(1, (length / reach).round()),
          _random.nextDouble() * 2 * math.pi,
          weight,
        ),
    ];
    return (t) {
      var sum = 0.0;
      for (final (cycles, phase, weight) in waves) {
        sum += weight * math.sin(2 * math.pi * cycles * t + phase);
      }
      return room * sum / 1.35;
    };
  }

  /// The outline as a hand would cut it: the same shape, a little off true.
  Path shape(Path exact) {
    final out = Path();
    for (final contour in exact.computeMetrics()) {
      final stray = _sway(contour.length);
      final steps = (contour.length / 2).ceil();
      for (var i = 0; i <= steps; i++) {
        final t = i / steps;
        final at = contour.getTangentForOffset(t * contour.length)!;
        final normal = Offset(-at.vector.dy, at.vector.dx);
        final point = at.position + normal * (shake * stray(t));
        if (i == 0) {
          out.moveTo(point.dx, point.dy);
        } else {
          out.lineTo(point.dx, point.dy);
        }
      }
      if (contour.isClosed) out.close();
    }
    return out;
  }

  /// The outline as one marker stroke: it sways slightly, swells and thins
  /// a little, and starts and ends lightly. A closed outline starts at
  /// [from] (a fraction of the way round), overruns its start and passes
  /// just beside it.
  Path line(Path exact, double width, {double from = 0, double taper = 0.3}) {
    final out = Path();
    for (final contour in exact.computeMetrics()) {
      final stray = _sway(contour.length);
      final press = _sway(contour.length);
      final closed = contour.isClosed;
      final travel = contour.length * (closed ? 1.04 : 1);
      final lead = math.min(width * 2.5, travel / 3);
      final steps = (travel / math.max(0.5, width / 8)).ceil();
      for (var i = 0; i <= steps; i++) {
        final t = i / steps;
        final along = t * travel;
        final at = contour.getTangentForOffset(
          closed ? (from * contour.length + along) % contour.length : along,
        )!;
        final normal = Offset(-at.vector.dy, at.vector.dx);
        final drift = closed ? width * 0.5 * (t - 0.5) : 0.0;
        final point =
            at.position +
            normal * (shake * stray(along / contour.length) + drift);
        final edge = math.min(along, travel - along) / lead;
        final light = 1 - taper * (1 - _ease(edge.clamp(0.0, 1.0)));
        final r =
            width / 2 * light * (1 + 0.07 * press(along / contour.length));
        out.addOval(Rect.fromCircle(center: point, radius: r));
      }
    }
    return out;
  }
}

/// Eases a marker stroke in and out at its ends.
double _ease(double t) => t * t * (3 - 2 * t);

/// The tile every stroke sits on.
void _tile(Canvas canvas, _Hand hand, double s) {
  final tile = Path()
    ..addRRect(RRect.fromLTRBR(10, 10, 246, 246, const Radius.circular(60)));
  final cut = hand.shape(tile);
  canvas.drawPath(cut, _fill(_ground));
}

void _draw(Canvas canvas, int size) {
  final s = size / 256.0;
  canvas.scale(s);
  final hand = _Hand(7, 1.6);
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
    final ico = File('windows/runner/resources/app_icon.ico')
      ..writeAsBytesSync(_ico(images));
    // ignore: avoid_print
    print(
      'ICO: ${ico.path} (${ico.lengthSync()} bytes, ${_sizes.length} sizes)',
    );
  });
}
