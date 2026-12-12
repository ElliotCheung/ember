import 'dart:math' as math;

import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/scheduler.dart';

import '../../hw/leds.dart';
import '../hand.dart';
import '../theme.dart';

/// The case, drawn by hand, with each of its lights showing what it is set
/// to: its colour, how bright it is, and whether it breathes, pulses or
/// strobes. Click a light to pick it.
///
/// The drawing is a sketch of an Enthusiast NUC from the front and above:
/// the lid with its skull, the front with its sockets, the power button at
/// the right and the front lights along the lower edge. Only the lights the
/// firmware lists are drawn.
class CasePicture extends StatefulWidget {
  final List<LedZone> zones;

  /// The picked light's type, ringed in the drawing.
  final int? selected;
  final ValueChanged<int> onSelect;
  const CasePicture({
    super.key,
    required this.zones,
    required this.selected,
    required this.onSelect,
  });

  @override
  State<CasePicture> createState() => _CasePictureState();
}

/// The colour a light shows while the computer is on, or null when it is
/// dark or the firmware's answer made no sense.
Color? litColor(LedZone zone, Color single) {
  if (!zone.lit) return null;
  final rgb = zone.rgb;
  if (rgb != null) return Color(0xFF000000 | rgb);
  final dual = zone.first(ItemKind.dualColor);
  if (dual != null) {
    return dual == 0
        ? const Color(0xFF2E7DFF)
        : zone.color == ColorKind.blueWhite
        ? const Color(0xFFFFFFFF)
        : const Color(0xFFFFB000);
  }
  return single;
}

/// How strongly a light shines [seconds] into its cycle, from 0 to 1.
/// The firmware counts speed in tenths of a cycle a second.
double glowAt(LedZone zone, double? seconds) {
  final full = (zone.first(ItemKind.brightness) ?? 100).clamp(0, 100) / 100;
  final style = zone.first(ItemKind.behavior) ?? 0;
  if (seconds == null || style == 0) return full;
  final speed = (zone.first(ItemKind.frequency) ?? 5).clamp(1, 10) / 10;
  final phase = (seconds * speed) % 1;
  final wave = switch (style) {
    1 => 0.12 + 0.88 * (0.5 - 0.5 * math.cos(2 * math.pi * phase)),
    2 => phase < 0.12 ? phase / 0.12 : math.pow(1 - (phase - 0.12) / 0.88, 2),
    _ => phase < 0.5 ? 1.0 : 0.04,
  };
  return full * wave;
}

bool _moves(LedZone zone) =>
    zone.lit && (zone.first(ItemKind.behavior) ?? 0) != 0;

class _CasePictureState extends State<CasePicture>
    with SingleTickerProviderStateMixin {
  /// Seconds since the drawing came alive; null while it stands still.
  final _clock = ValueNotifier<double?>(null);
  late final Ticker _ticker = createTicker(
    (elapsed) => _clock.value = elapsed.inMicroseconds / 1e6,
  );

  @override
  void dispose() {
    _ticker.dispose();
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final art = _Art.instance;
    final zones = [
      for (final zone in widget.zones)
        if (art.lights.containsKey(zone.type)) zone,
    ];
    // Lights that breathe, pulse or strobe do so in the drawing too, unless
    // Windows is set to show no animations.
    final alive = !MediaQuery.disableAnimationsOf(context) && zones.any(_moves);
    if (alive && !_ticker.isActive) {
      _ticker.start();
    } else if (!alive && _ticker.isActive) {
      _ticker.stop();
      _clock.value = null;
    }
    final dark = context.dark;
    final ink = dark ? const Color(0xFFF3F1EA) : const Color(0xFF1F1E1B);
    final types = {for (final zone in zones) zone.type};
    return LayoutBuilder(
      builder: (context, box) {
        final width = math.min(box.maxWidth, _Art.width);
        final scale = width / _Art.width;
        return Center(
          child: SizedBox(
            width: width,
            height: _Art.height * scale,
            child: Stack(
              children: [
                Positioned.fill(
                  child: RepaintBoundary(
                    child: CustomPaint(painter: _BodyPainter(dark)),
                  ),
                ),
                Positioned.fill(
                  child: CustomPaint(
                    painter: _LightPainter(zones, context.accent, dark, _clock),
                  ),
                ),
                Positioned.fill(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _InkPainter(
                        types,
                        types.contains(widget.selected)
                            ? widget.selected
                            : null,
                        ink,
                        context.accent,
                      ),
                    ),
                  ),
                ),
                for (final zone in zones)
                  Positioned.fromRect(
                    rect: _scaled(
                      art.lights[zone.type]!.reach.shift(
                        const Offset(0, -_Art.lift),
                      ),
                      scale,
                    ),
                    child: Tooltip(
                      message: zone.name,
                      child: Semantics(
                        button: true,
                        label: zone.name,
                        selected: zone.type == widget.selected,
                        child: HoverButton(
                          key: ValueKey('case-zone-${zone.type}'),
                          cursor: SystemMouseCursors.click,
                          onPressed: () => widget.onSelect(zone.type),
                          builder: (context, states) => FocusBorder(
                            focused: states.isFocused,
                            child: const SizedBox.expand(),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

Rect _scaled(Rect r, double s) =>
    Rect.fromLTRB(r.left * s, r.top * s, r.right * s, r.bottom * s);

/// One light in the drawing.
class _Light {
  /// The lit shape, cut a little off its outline.
  final Path fill;

  /// Holes in the lit shape that stay dark.
  final Path? holes;

  /// Its outline and any detail, in ink.
  final Path ink;

  /// The marker ring drawn round it when it is picked.
  final Path ring;

  /// Where a click counts as this light.
  final Rect reach;

  /// How far its glow spreads.
  final double spread;
  const _Light(
    this.fill,
    this.ink,
    this.ring,
    this.reach,
    this.spread, {
    this.holes,
  });
}

/// The drawing itself, in its own units, made once. The hand is seeded, so
/// it is the same drawing every time.
class _Art {
  static const width = 560.0, height = 236.0;

  /// The drawing's own top margin, trimmed when it is shown.
  static const lift = 26.0;
  static final instance = _Art._();

  late final Path lidFill, frontFill, feet, shadow, bodyInk, detailInk;
  final lights = <int, _Light>{};

  _Art._() {
    final hand = Hand(11, 1.5);
    // The fills are cut by a second, looser hand, so the colour sits a
    // little off the ink.
    final brush = Hand(23, 2.6);
    const pen = 3.4, fine = 2.3;

    final lid = _rounded(const [
      Offset(62, 160),
      Offset(498, 160),
      Offset(446, 44),
      Offset(114, 44),
    ], 14);
    final front = _rounded(const [
      Offset(62, 160),
      Offset(498, 160),
      Offset(498, 226),
      Offset(62, 226),
    ], 10);
    lidFill = brush.shape(lid.shift(const Offset(2.5, 1.5)));
    frontFill = brush.shape(front.shift(const Offset(-2, 2.5)));
    feet = Path()
      ..addPath(
        brush.shape(
          Path()..addRRect(
            RRect.fromLTRBR(100, 226, 150, 236, const Radius.circular(4)),
          ),
        ),
        const Offset(1, 1),
      )
      ..addPath(
        brush.shape(
          Path()..addRRect(
            RRect.fromLTRBR(410, 226, 460, 236, const Radius.circular(4)),
          ),
        ),
        const Offset(1, 1),
      );
    shadow = Path()..addOval(const Rect.fromLTRB(70, 222, 500, 252));

    bodyInk = Path()
      ..addPath(hand.line(lid, pen, from: 0.3, taper: 0.2), Offset.zero)
      ..addPath(
        hand.line(
          Path()
            ..moveTo(62, 166)
            ..lineTo(62, 216)
            ..quadraticBezierTo(62, 226, 72, 226)
            ..lineTo(488, 226)
            ..quadraticBezierTo(498, 226, 498, 216)
            ..lineTo(498, 166),
          pen,
        ),
        Offset.zero,
      );
    for (final x in const [100.0, 410.0]) {
      bodyInk.addPath(
        hand.line(
          Path()
            ..moveTo(x, 228)
            ..lineTo(x + 2, 236)
            ..lineTo(x + 48, 236)
            ..lineTo(x + 50, 228),
          fine,
        ),
        Offset.zero,
      );
    }

    // The front, left to right: the remote's eye, the card slot, the small
    // socket, two large ones and the headset jack.
    detailInk = Path();
    void detail(Path exact) =>
        detailInk.addPath(hand.line(exact, fine, taper: 0.4), Offset.zero);
    detail(
      Path()
        ..addOval(Rect.fromCircle(center: const Offset(92, 186), radius: 3.5)),
    );
    detail(
      Path()
        ..moveTo(116, 186)
        ..lineTo(176, 186),
    );
    detail(
      Path()..addRRect(
        RRect.fromLTRBR(204, 181, 228, 191, const Radius.circular(5)),
      ),
    );
    for (final x in const [252.0, 306.0]) {
      detail(
        Path()..addRRect(
          RRect.fromLTRBR(x, 179, x + 36, 193, const Radius.circular(2)),
        ),
      );
    }
    detail(
      Path()
        ..addOval(Rect.fromCircle(center: const Offset(372, 186), radius: 6)),
    );

    Path ring(Rect around, int seed) => Hand(
      seed,
      1.8,
    ).line(Path()..addOval(around), 3.2, from: 0.62, taper: 0.55);

    // Power button, at the right of the front.
    const button = Offset(456, 186);
    final buttonEdge = Path()
      ..addOval(Rect.fromCircle(center: button, radius: 14));
    lights[0] = _Light(
      brush.shape(buttonEdge.shift(const Offset(1.5, -1))),
      Path()
        ..addPath(hand.line(buttonEdge, fine, from: 0.8), Offset.zero)
        ..addPath(
          hand.line(
            Path()..addArc(
              Rect.fromCircle(center: button, radius: 6.5),
              -math.pi / 2 + 0.7,
              2 * math.pi - 1.4,
            ),
            1.8,
          ),
          Offset.zero,
        )
        ..addPath(
          hand.line(
            Path()
              ..moveTo(button.dx, button.dy - 9)
              ..lineTo(button.dx, button.dy - 2),
            1.8,
          ),
          Offset.zero,
        ),
      ring(Rect.fromCircle(center: button, radius: 24), 31),
      Rect.fromCircle(center: button, radius: 22),
      9,
    );

    // Drive light, a small lamp beside the button.
    const drive = Offset(416, 186);
    final driveEdge = Path()
      ..addOval(Rect.fromCircle(center: drive, radius: 5));
    lights[1] = _Light(
      brush.shape(driveEdge.shift(const Offset(0.8, -0.6))),
      hand.line(driveEdge, 1.8, from: 0.2),
      ring(Rect.fromCircle(center: drive, radius: 14), 37),
      Rect.fromCircle(center: drive, radius: 13),
      6,
    );

    // The skull on the lid, lying back as the lid does.
    const centre = Offset(280, 100);
    final lie = Matrix4.identity()
      ..translateByDouble(centre.dx, centre.dy, 0, 1)
      ..scaleByDouble(1.55, 0.98, 1, 1);
    Path lying(Path flat) => flat.transform(lie.storage);
    final skull = lying(
      Path()
        ..moveTo(-13, 17)
        ..cubicTo(-13, 10, -23, 9, -23, -5)
        ..cubicTo(-23, -21, -11, -28, 0, -28)
        ..cubicTo(11, -28, 23, -21, 23, -5)
        ..cubicTo(23, 9, 13, 10, 13, 17)
        ..lineTo(13, 26)
        ..lineTo(-13, 26)
        ..close(),
    );
    final eyes = Path()
      ..addPath(
        lying(Path()..addOval(const Rect.fromLTRB(-16, -10, -4, 3))),
        Offset.zero,
      )
      ..addPath(
        lying(Path()..addOval(const Rect.fromLTRB(4, -10, 16, 3))),
        Offset.zero,
      );
    final nose = lying(
      Path()
        ..moveTo(0, 6)
        ..lineTo(-3.2, 13)
        ..lineTo(3.2, 13)
        ..close(),
    );
    final skullInk = Path()
      ..addPath(hand.line(skull, 2.8, from: 0.55, taper: 0.2), Offset.zero)
      ..addPath(brush.shape(nose), Offset.zero);
    for (final x in const [-6.5, 0.0, 6.5]) {
      skullInk.addPath(
        hand.line(
          lying(
            Path()
              ..moveTo(x, 19)
              ..lineTo(x, 26),
          ),
          1.8,
        ),
        Offset.zero,
      );
    }
    final eyeFill = brush.shape(eyes);
    final skullBox = skull.getBounds();
    lights[2] = _Light(
      brush.shape(skull.shift(const Offset(2, -1.2))),
      skullInk,
      ring(skullBox.inflate(13), 41),
      skullBox.inflate(8),
      16,
      holes: eyeFill,
    );
    // The eyes are a light of their own on the cases that have them.
    final eyeBox = eyes.getBounds();
    lights[3] = _Light(
      eyeFill,
      Path(),
      ring(eyeBox.inflate(7), 43),
      eyeBox.inflate(3),
      8,
    );

    // Front lights one to three, bars along the lower edge of the front.
    for (final (i, x) in const [84.0, 222.0, 360.0].indexed) {
      final bar = Path()
        ..addRRect(
          RRect.fromLTRBR(x, 206, x + 116, 215, const Radius.circular(4.5)),
        );
      lights[4 + i] = _Light(
        brush.shape(bar.shift(const Offset(1.5, -0.8))),
        hand.line(bar, 1.9, from: 0.1 + 0.2 * i),
        ring(Rect.fromLTRB(x - 12, 196, x + 128, 225), 47 + i),
        Rect.fromLTRB(x - 4, 199, x + 120, 222),
        9,
      );
    }
  }

  /// A closed outline through [corners], each rounded by [radius].
  static Path _rounded(List<Offset> corners, double radius) {
    final path = Path();
    for (var i = 0; i < corners.length; i++) {
      final at = corners[i];
      final before = corners[(i - 1 + corners.length) % corners.length];
      final after = corners[(i + 1) % corners.length];
      final enter = at + (before - at) / (before - at).distance * radius;
      final leave = at + (after - at) / (after - at).distance * radius;
      if (i == 0) {
        path.moveTo(enter.dx, enter.dy);
      } else {
        path.lineTo(enter.dx, enter.dy);
      }
      path.quadraticBezierTo(at.dx, at.dy, leave.dx, leave.dy);
    }
    return path..close();
  }
}

void _fit(Canvas canvas, Size size) => canvas
  ..scale(size.width / _Art.width)
  ..translate(0, -_Art.lift);

/// The case itself: loose washes of grey under the ink.
class _BodyPainter extends CustomPainter {
  final bool dark;
  const _BodyPainter(this.dark);

  @override
  void paint(Canvas canvas, Size size) {
    _fit(canvas, size);
    final art = _Art.instance;
    canvas.drawPath(
      art.shadow,
      Paint()
        ..color = Color(dark ? 0x59000000 : 0x241F1E1B)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9),
    );
    Paint wash(int light, int night) =>
        Paint()..color = Color(dark ? night : light);
    canvas.drawPath(art.feet, wash(0xFF5F5B55, 0xFF22211F));
    canvas.drawPath(art.lidFill, wash(0xFF98938A, 0xFF5D5A55));
    canvas.drawPath(art.frontFill, wash(0xFF7E7971, 0xFF4A4743));
  }

  @override
  bool shouldRepaint(_BodyPainter old) => old.dark != dark;
}

/// The lights: a glow, then the lit shape in its colour. This is the only
/// layer that moves.
class _LightPainter extends CustomPainter {
  final List<LedZone> zones;
  final Color single;
  final bool dark;
  final ValueNotifier<double?> clock;
  _LightPainter(this.zones, this.single, this.dark, this.clock)
    : super(repaint: clock);

  @override
  void paint(Canvas canvas, Size size) {
    _fit(canvas, size);
    final art = _Art.instance;
    final unlit = Color(dark ? 0xFF2B2A28 : 0xFF57534D);
    final hasEyes = zones.any((zone) => zone.type == 3);
    for (final zone in zones) {
      final light = art.lights[zone.type]!;
      final color = litColor(zone, single);
      final glow = color == null ? 0.0 : glowAt(zone, clock.value);
      if (color != null && glow > 0.02) {
        canvas.drawPath(
          light.fill,
          Paint()
            ..color = color.withValues(alpha: 0.75 * glow)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, light.spread),
        );
      }
      canvas.drawPath(
        light.fill,
        Paint()
          ..color = color == null
              ? unlit
              : Color.lerp(unlit, color, 0.15 + 0.85 * glow)!,
      );
      // The skull's eyes are holes unless they are a light themselves.
      if (light.holes != null && !hasEyes) {
        canvas.drawPath(light.holes!, Paint()..color = unlit);
      }
    }
  }

  @override
  bool shouldRepaint(_LightPainter old) =>
      old.zones != zones || old.single != single || old.dark != dark;
}

/// Everything drawn with the marker: the case, its sockets, each light's
/// outline and the ring round the picked one.
class _InkPainter extends CustomPainter {
  final Set<int> types;
  final int? selected;
  final Color ink, ring;
  const _InkPainter(this.types, this.selected, this.ink, this.ring);

  @override
  void paint(Canvas canvas, Size size) {
    _fit(canvas, size);
    final art = _Art.instance;
    final pen = Paint()..color = ink;
    canvas.drawPath(art.bodyInk, pen);
    canvas.drawPath(art.detailInk, pen);
    // The power button is on the case whether or not its light can be set.
    for (final type in {0, ...types}) {
      canvas.drawPath(art.lights[type]!.ink, pen);
    }
    final picked = selected == null ? null : art.lights[selected];
    if (picked != null) {
      canvas.drawPath(picked.ring, Paint()..color = ring);
    }
  }

  @override
  bool shouldRepaint(_InkPainter old) =>
      old.selected != selected ||
      old.ink != ink ||
      old.ring != ring ||
      old.types.length != types.length ||
      !old.types.containsAll(types);
}
