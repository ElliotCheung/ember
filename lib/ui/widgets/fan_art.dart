import 'dart:math' as math;

import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../hand.dart';
import '../theme.dart';
import 'common.dart';
import 'kit.dart';

/// The cooling page's drawings: a fan that turns as a stop-frame film does,
/// a thermometer, the three breezes of the fan modes and a slider. All of
/// them are drawn the way the app's mark is, by a seeded [Hand]: an ink line
/// that wavers a little, over colour that sits slightly off it.

Color _ink(BuildContext context) =>
    context.dark ? const Color(0xFFF3F1EA) : const Color(0xFF1F1E1B);

Offset _polar(double radius, double angle) =>
    Offset(50 + radius * math.cos(angle), 50 + radius * math.sin(angle));

/// One drawing of the fan. A turning fan is shown as a run of these, each
/// drawn afresh by a different hand, the way an animator redraws every frame
/// of a film: the lines never sit quite where they sat the frame before.
class _FanTake {
  _FanTake(int take) {
    final hand = Hand(31 + 17 * take, 1.25);
    final wander = math.Random(500 + take);
    double nudge(double reach) => (wander.nextDouble() * 2 - 1) * reach;
    Offset stray(double reach) => Offset(nudge(reach), nudge(reach));

    final ring = Path()
      ..addOval(
        Rect.fromCircle(center: const Offset(50, 50) + stray(0.5), radius: 45),
      );
    ringWash = hand.shape(
      Path()..addOval(
        Rect.fromCircle(
          center: const Offset(51.5, 51) + stray(0.9),
          radius: 44,
        ),
      ),
    );
    ringInk = hand.line(ring, 2.3, from: (0.62 + 0.17 * take) % 1);
    final blades = Path(), washes = Path();
    for (var i = 0; i < _count; i++) {
      final a = 2 * math.pi * i / _count + nudge(0.035);
      final blade = _blade(a, 1 + nudge(0.03));
      washes.addPath(
        hand.shape(blade.shift(const Offset(1.3, -0.9) + stray(0.7))),
        Offset.zero,
      );
      blades.addPath(
        hand.line(blade, 1.5, from: 0.1 + 0.3 * wander.nextDouble()),
        Offset.zero,
      );
    }
    bladeWash = washes;
    bladeInk = blades;
    hubWash = hand.shape(
      Path()..addOval(
        Rect.fromCircle(
          center: const Offset(50.6, 49.6) + stray(0.5),
          radius: 9.5,
        ),
      ),
    );
    hubInk = hand.line(
      Path()
        ..addOval(Rect.fromCircle(center: const Offset(50, 50), radius: 9.5)),
      1.6,
      from: (0.3 + 0.23 * take) % 1,
    );
    pin = const Offset(50, 50) + stray(0.4);
  }

  /// How many different drawings the film cycles through.
  static const count = 6;
  static const _count = 7;
  static final _made = <int, _FanTake>{};

  /// The drawing for a frame, made the first time it is shown.
  static _FanTake of(int frame) =>
      _made.putIfAbsent(frame % count, () => _FanTake(frame % count));

  late final Path ringWash, ringInk, bladeWash, bladeInk, hubWash, hubInk;
  late final Offset pin;

  /// One swept blade, leaning the way the fan turns, [reach] times as long
  /// as it is meant to be.
  static Path _blade(double a, double reach) {
    final root = _polar(10.5, a - 0.32);
    final tip = _polar(37 * reach, a + 0.2);
    final heel = _polar(35.5 * reach, a + 0.56);
    final back = _polar(10.5, a + 0.36);
    final lead = _polar(27 * reach, a - 0.3);
    final crown = _polar(40 * reach, a + 0.4);
    final trail = _polar(22 * reach, a + 0.62);
    return Path()
      ..moveTo(root.dx, root.dy)
      ..quadraticBezierTo(lead.dx, lead.dy, tip.dx, tip.dy)
      ..quadraticBezierTo(crown.dx, crown.dy, heel.dx, heel.dy)
      ..quadraticBezierTo(trail.dx, trail.dy, back.dx, back.dy)
      ..close();
  }
}

/// How many drawings a second a turning fan is shown in. A film drawn by
/// hand shows each drawing for a tenth of a second or so; that is what
/// makes it look drawn and not computed.
const fanFramesPerSecond = 10;

/// How many turns a second the drawing makes for a fan at [rpm]. A real
/// fan turns far too fast to draw, so this is slower, but a faster fan
/// still looks faster. The top speed keeps each drawing less than half a
/// blade on from the last, or the fan would seem to turn backwards.
double turnsFor(int rpm) => rpm <= 0 ? 0 : (rpm / 6000).clamp(0.1, 0.6);

/// A fan, drawn by hand as a stop-frame film: while [rpm] is above zero it
/// is redrawn [fanFramesPerSecond] times a second, each drawing a step
/// further round and in a slightly different hand, a bigger step for a
/// faster fan. It holds one drawing while the fan stands still or Windows
/// is set to show no animations.
class FanSketch extends StatefulWidget {
  final int rpm;
  final double size;

  /// Draw the blades in the accent colour: the fan is held at a level.
  final bool held;
  const FanSketch({
    super.key,
    required this.rpm,
    this.size = 64,
    this.held = false,
  });

  @override
  State<FanSketch> createState() => _FanSketchState();
}

/// Which drawing of the film is showing, and how far round the blades are.
typedef FanPose = ({int frame, double angle});

class _FanSketchState extends State<FanSketch>
    with SingleTickerProviderStateMixin {
  final _pose = ValueNotifier<FanPose>((frame: 0, angle: 0.35));

  /// The film frame the ticker last showed, counted from when it started.
  int _shown = 0;
  late final Ticker _ticker = createTicker((elapsed) {
    final due = elapsed.inMicroseconds * fanFramesPerSecond ~/ 1000000;
    if (due == _shown) return;
    // After a stall the fan takes up where it was, it does not leap.
    final steps = math.min(due - _shown, 2);
    _shown = due;
    final pose = _pose.value;
    _pose.value = (
      frame: pose.frame + 1,
      angle:
          (pose.angle +
              steps * 2 * math.pi * turnsFor(widget.rpm) / fanFramesPerSecond) %
          (2 * math.pi),
    );
  });

  @override
  void dispose() {
    _ticker.dispose();
    _pose.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final turning = widget.rpm > 0 && !MediaQuery.disableAnimationsOf(context);
    if (turning && !_ticker.isActive) {
      _shown = 0;
      _ticker.start();
    } else if (!turning && _ticker.isActive) {
      _ticker.stop();
    }
    final ink = _ink(context);
    final blade = widget.held
        ? context.accent
        : context.dark
        ? const Color(0xFFD8CDB8)
        : const Color(0xFFE9DFCB);
    final accent = context.accent;
    final dark = context.dark;
    return Semantics(
      label: widget.rpm > 0 ? 'Fan turning' : 'Fan standing still',
      child: SizedBox.square(
        dimension: widget.size,
        child: RepaintBoundary(
          child: ValueListenableBuilder<FanPose>(
            valueListenable: _pose,
            builder: (context, pose, _) => Stack(
              children: [
                // The ring is redrawn too, on every other frame: it stands
                // still, so it only shivers.
                Positioned.fill(
                  child: CustomPaint(
                    painter: _RingPainter(pose.frame ~/ 2, ink, accent, dark),
                  ),
                ),
                Positioned.fill(
                  child: Transform.rotate(
                    angle: pose.angle,
                    child: CustomPaint(
                      painter: _BladePainter(pose.frame, ink, blade),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final int take;
  final Color ink, accent;
  final bool dark;
  const _RingPainter(this.take, this.ink, this.accent, this.dark);

  @override
  void paint(Canvas canvas, Size size) {
    final art = _FanTake.of(take);
    canvas.scale(size.width / 100);
    canvas.drawPath(
      art.ringWash,
      Paint()..color = accent.withValues(alpha: dark ? .16 : .11),
    );
    canvas.drawPath(art.ringInk, Paint()..color = ink);
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.take != take ||
      old.ink != ink ||
      old.accent != accent ||
      old.dark != dark;
}

class _BladePainter extends CustomPainter {
  /// Which drawing of the film to show.
  final int take;
  final Color ink, blade;
  const _BladePainter(this.take, this.ink, this.blade);

  @override
  void paint(Canvas canvas, Size size) {
    final art = _FanTake.of(take);
    canvas.scale(size.width / 100);
    canvas.drawPath(art.bladeWash, Paint()..color = blade);
    canvas.drawPath(art.bladeInk, Paint()..color = ink);
    canvas.drawPath(art.hubWash, Paint()..color = blade);
    canvas.drawPath(art.hubInk, Paint()..color = ink);
    canvas.drawCircle(art.pin, 1.9, Paint()..color = ink);
  }

  @override
  bool shouldRepaint(_BladePainter old) =>
      old.take != take || old.ink != ink || old.blade != blade;
}

class _ThermoArt {
  _ThermoArt._() {
    final hand = Hand(57, 0.9);
    final tube = Path()
      ..addRRect(RRect.fromLTRBR(15, 5, 29, 74, const Radius.circular(7)));
    final bulb = Path()
      ..addOval(Rect.fromCircle(center: const Offset(22, 81), radius: 13));
    final outline = Path.combine(PathOperation.union, tube, bulb);
    glass = hand.shape(outline.shift(const Offset(1.2, 0.8)));
    ink = hand.line(outline, 1.9, from: 0.55);
    final marks = Path();
    for (final celsius in const [40, 60, 80]) {
      final y = levelFor(celsius.toDouble());
      marks.addPath(
        hand.line(
          Path()
            ..moveTo(32.5, y)
            ..lineTo(celsius == 60 ? 40 : 37.5, y + 0.4),
          1.3,
        ),
        Offset.zero,
      );
    }
    ticks = marks;
  }
  static final instance = _ThermoArt._();
  late final Path glass, ink, ticks;

  /// Where the column stands for a temperature: 20 °C at the bulb, 100 °C
  /// at the top.
  static double levelFor(double celsius) =>
      68 - 58 * ((celsius - 20) / 80).clamp(0.0, 1.0);

  /// The mercury: a bulb with a column up to [celsius].
  static Path mercury(int celsius) {
    final top = levelFor(celsius.toDouble());
    final exact = Path.combine(
      PathOperation.union,
      Path()
        ..addRRect(RRect.fromLTRBR(19, top, 25, 80, const Radius.circular(3))),
      Path()
        ..addOval(Rect.fromCircle(center: const Offset(22, 81), radius: 8.6)),
    );
    return Hand(celsius, 0.5).shape(exact);
  }
}

/// A thermometer, drawn by hand, filled as far as [celsius]: ochre while
/// the part is cool, clay as it warms, red when it is hot.
class ThermoSketch extends StatelessWidget {
  final int celsius;
  final double height;
  const ThermoSketch({super.key, required this.celsius, this.height = 64});

  @override
  Widget build(BuildContext context) {
    final fill = celsius >= 85
        ? context.bad
        : celsius >= 65
        ? context.accent
        : const Color(0xFFE3B657);
    return Semantics(
      label: 'Thermometer',
      child: SizedBox(
        width: height * 0.46,
        height: height,
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _ThermoPainter(celsius, _ink(context), fill, context.dark),
          ),
        ),
      ),
    );
  }
}

class _ThermoPainter extends CustomPainter {
  final int celsius;
  final Color ink, fill;
  final bool dark;
  const _ThermoPainter(this.celsius, this.ink, this.fill, this.dark);

  @override
  void paint(Canvas canvas, Size size) {
    final art = _ThermoArt.instance;
    canvas.scale(size.height / 100);
    canvas.drawPath(
      art.glass,
      Paint()..color = dark ? const Color(0x24F3F1EA) : const Color(0xFFF1EADB),
    );
    canvas.drawPath(_ThermoArt.mercury(celsius), Paint()..color = fill);
    canvas.drawPath(art.ink, Paint()..color = ink);
    canvas.drawPath(art.ticks, Paint()..color = ink);
  }

  @override
  bool shouldRepaint(_ThermoPainter old) =>
      old.celsius != celsius ||
      old.ink != ink ||
      old.fill != fill ||
      old.dark != dark;
}

class _BreezeArt {
  _BreezeArt._() {
    for (var strength = 1; strength <= 3; strength++) {
      final hand = Hand(70 + strength, 0.6);
      final out = Path();
      final rows = const [
        [(15.0, 30.0)],
        [(10.0, 31.0), (20.0, 24.0)],
        [(7.0, 26.0), (15.0, 33.0), (23.0, 22.0)],
      ][strength - 1];
      for (final (y, reach) in rows) {
        out.addPath(hand.line(_gust(y, reach), 1.9, taper: 0.45), Offset.zero);
      }
      lines.add(out);
    }
  }
  static final instance = _BreezeArt._();
  final List<Path> lines = [];

  /// One gust: a long soft wave that ends in a curl.
  static Path _gust(double y, double reach) => Path()
    ..moveTo(2, y + 1)
    ..cubicTo(reach * 0.3, y - 2.6, reach * 0.55, y + 2.6, reach - 3, y)
    ..cubicTo(reach + 3.5, y - 1.8, reach + 4.5, y - 7.5, reach, y - 7.6)
    ..cubicTo(reach - 3.6, y - 7.6, reach - 3.8, y - 3.4, reach - 0.6, y - 3.2);
}

/// One, two or three gusts of wind: how hard a fan mode blows.
class Breeze extends StatelessWidget {
  final int strength;
  final bool selected;
  const Breeze({super.key, required this.strength, this.selected = false});

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 36,
    height: 28,
    child: CustomPaint(
      painter: _BreezePainter(
        strength.clamp(1, 3),
        selected ? context.accent : _ink(context).withValues(alpha: .78),
      ),
    ),
  );
}

class _BreezePainter extends CustomPainter {
  final int strength;
  final Color color;
  const _BreezePainter(this.strength, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 40);
    canvas.drawPath(
      _BreezeArt.instance.lines[strength - 1],
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_BreezePainter old) =>
      old.strength != strength || old.color != color;
}

/// A reading with its drawing: the picture at the left, the name and the
/// number beside it.
class PictureStat extends StatelessWidget {
  final Widget picture;
  final String label, value;
  final String? unit, note;
  const PictureStat({
    super.key,
    required this.picture,
    required this.label,
    required this.value,
    this.unit,
    this.note,
  });

  @override
  Widget build(BuildContext context) => Panel(
    padding: const EdgeInsets.fromLTRB(14, 12, 16, 12),
    child: Row(
      children: [
        SizedBox(width: 64, height: 64, child: Center(child: picture)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.caption,
              ),
              const SizedBox(height: 4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(value, style: context.serif(26)),
                  if (unit != null) ...[
                    const SizedBox(width: 4),
                    Text(unit!, style: context.bodySecondary),
                  ],
                ],
              ),
              if (note != null) ...[
                const SizedBox(height: 2),
                Text(
                  note!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.caption,
                ),
              ],
            ],
          ),
        ),
      ],
    ),
  );
}

/// A slider drawn by hand: an ink line, a marker stroke as far as the
/// value, and a knob. Drag it, click the line, or use the arrow keys.
class HandSlider extends StatefulWidget {
  final int value, min, max;
  final ValueChanged<int>? onChanged;

  /// Called once when a change is over: the drag ends, the click is let
  /// go, the key comes up. For work that should not be done at every step
  /// on the way, such as writing to a file or to the firmware.
  final ValueChanged<int>? onChangeEnd;

  /// Read out by screen readers after the number, such as "percent".
  final String unit;
  const HandSlider({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.onChangeEnd,
    this.unit = '',
  });

  @override
  State<HandSlider> createState() => _HandSliderState();
}

class _HandSliderState extends State<HandSlider> {
  static const _inset = 14.0, _height = 36.0;
  final _node = FocusNode(debugLabel: 'slider');

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  bool _focused = false;
  double _width = 0;
  Path? _track, _stroke;

  void _layout(double width) {
    if (width == _width && _track != null) return;
    _width = width;
    final hand = Hand(width.round(), 1.2);
    final line = Path()
      ..moveTo(_inset, _height / 2)
      ..lineTo(width - _inset, _height / 2);
    _track = hand.line(line, 2.2, taper: 0.5);
    _stroke = Hand(width.round() + 1, 1.2).line(line, 6.5, taper: 0.5);
  }

  /// The value as of the last change, which can be ahead of the widget's
  /// when two keys arrive between frames.
  late int _value = widget.value;

  @override
  void didUpdateWidget(HandSlider old) {
    super.didUpdateWidget(old);
    _value = widget.value;
  }

  void _set(int value) {
    final next = value.clamp(widget.min, widget.max);
    if (next == _value) return;
    _value = next;
    _moved = true;
    widget.onChanged?.call(next);
  }

  /// Whether the value moved since the last [HandSlider.onChangeEnd].
  bool _moved = false;

  void _end() {
    if (!_moved) return;
    _moved = false;
    widget.onChangeEnd?.call(_value);
  }

  void _at(double x) {
    final span = _width - 2 * _inset;
    if (span <= 0) return;
    final t = ((x - _inset) / span).clamp(0.0, 1.0);
    _set((widget.min + t * (widget.max - widget.min)).round());
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (widget.onChanged == null) return KeyEventResult.ignored;
    if (event is KeyUpEvent) {
      _end();
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final step =
        key == LogicalKeyboardKey.arrowRight ||
            key == LogicalKeyboardKey.arrowUp
        ? 1
        : key == LogicalKeyboardKey.arrowLeft ||
              key == LogicalKeyboardKey.arrowDown
        ? -1
        : key == LogicalKeyboardKey.pageUp
        ? 10
        : key == LogicalKeyboardKey.pageDown
        ? -10
        : key == LogicalKeyboardKey.home
        ? widget.min - _value
        : key == LogicalKeyboardKey.end
        ? widget.max - _value
        : 0;
    if (step == 0) return KeyEventResult.ignored;
    _set(_value + step);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onChanged != null;
    final unit = widget.unit.isEmpty ? '' : ' ${widget.unit}';
    return Semantics(
      slider: true,
      enabled: enabled,
      value: '${widget.value}$unit',
      increasedValue: '${math.min(widget.max, widget.value + 1)}$unit',
      decreasedValue: '${math.max(widget.min, widget.value - 1)}$unit',
      onIncrease: enabled
          ? () {
              _set(_value + 1);
              _end();
            }
          : null,
      onDecrease: enabled
          ? () {
              _set(_value - 1);
              _end();
            }
          : null,
      child: Focus(
        focusNode: _node,
        canRequestFocus: enabled,
        onFocusChange: (focused) {
          if (!focused) _end();
          setState(() => _focused = focused);
        },
        onKeyEvent: _key,
        child: FocusBorder(
          focused: _focused,
          child: LayoutBuilder(
            builder: (context, box) {
              _layout(box.maxWidth);
              return MouseRegion(
                cursor: enabled
                    ? SystemMouseCursors.click
                    : SystemMouseCursors.basic,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: enabled
                      ? (d) {
                          _node.requestFocus();
                          _at(d.localPosition.dx);
                        }
                      : null,
                  onHorizontalDragStart: enabled
                      ? (d) {
                          _node.requestFocus();
                          _at(d.localPosition.dx);
                        }
                      : null,
                  onHorizontalDragUpdate: enabled
                      ? (d) => _at(d.localPosition.dx)
                      : null,
                  onTapUp: enabled ? (_) => _end() : null,
                  onTapCancel: enabled ? _end : null,
                  onHorizontalDragEnd: enabled ? (_) => _end() : null,
                  onHorizontalDragCancel: enabled ? _end : null,
                  child: Opacity(
                    opacity: enabled ? 1 : .5,
                    child: SizedBox(
                      height: _height,
                      width: double.infinity,
                      child: CustomPaint(
                        painter: _SliderPainter(
                          track: _track!,
                          stroke: _stroke!,
                          at:
                              _inset +
                              (box.maxWidth - 2 * _inset) *
                                  (widget.value - widget.min) /
                                  math.max(1, widget.max - widget.min),
                          ink: _ink(context),
                          accent: context.accent,
                          paper: context.card,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _SliderPainter extends CustomPainter {
  final Path track, stroke;
  final double at;
  final Color ink, accent, paper;
  const _SliderPainter({
    required this.track,
    required this.stroke,
    required this.at,
    required this.ink,
    required this.accent,
    required this.paper,
  });

  static final _knob = Hand(
    91,
    0.7,
  ).line(Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: 9)), 1.9);
  static final _knobFill = Hand(
    92,
    0.6,
  ).shape(Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: 9)));
  static final _dot = Hand(93, 0.5).shape(
    Path()
      ..addOval(Rect.fromCircle(center: const Offset(0.8, -0.5), radius: 4.2)),
  );

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(track, Paint()..color = ink.withValues(alpha: .55));
    canvas.save();
    canvas.clipRect(Rect.fromLTRB(0, 0, at, size.height));
    canvas.drawPath(stroke, Paint()..color = accent);
    canvas.restore();
    canvas.translate(at, size.height / 2);
    canvas.drawPath(_knobFill, Paint()..color = paper);
    canvas.drawPath(_dot, Paint()..color = accent);
    canvas.drawPath(_knob, Paint()..color = ink);
  }

  @override
  bool shouldRepaint(_SliderPainter old) =>
      old.at != at ||
      old.track != track ||
      old.ink != ink ||
      old.accent != accent ||
      old.paper != paper;
}
