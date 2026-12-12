import 'dart:math' as math;
import 'dart:ui';

/// A steady hand with a marker: turns exact outlines into drawn ones.
/// Seeded, so the same drawing comes out every time.
class Hand {
  Hand(int seed, this.shake) : _random = math.Random(seed);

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
