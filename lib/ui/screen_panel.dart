import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../hw/monitor.dart';
import 'theme.dart';

/// One of this computer's addresses, and what its network is called.
typedef NetAddress = ({String name, String address});

/// Everything the USB screen shows, gathered in one place so the same
/// picture can be drawn for the screen, for the preview and in the tests.
class PanelData {
  final String host;
  final DateTime now;
  final Reading reading;

  /// Processor load, oldest first.
  final List<double> load;

  /// Windows' own account of the session: see `RawHw.session`.
  final Map<String, dynamic> session;

  /// This computer's addresses, the ones worth reaching it by.
  final List<NetAddress> addresses;

  const PanelData({
    required this.host,
    required this.now,
    this.reading = const Reading(),
    this.load = const [],
    this.session = const {},
    this.addresses = const [],
  });

  /// Who is looking at this computer, in a few words.
  String get presence {
    final state = session['state'], client = '${session['client'] ?? ''}';
    if (state == 4) return 'Signed in, nobody connected';
    if (session['protocol'] == 2) {
      return client.isEmpty
          ? 'Remote Desktop connected'
          : 'Remote Desktop from $client';
    }
    return 'Signed in at this computer';
  }

  bool get remote => session['protocol'] == 2 && session['state'] != 4;
}

/// A private address's label: Tailscale's range by its name, the rest by
/// what Windows calls the adapter.
String addressLabel(String adapter, String address) {
  final parts = address.split('.').map(int.tryParse).toList();
  if (parts.length == 4 &&
      parts[0] == 100 &&
      parts[1] != null &&
      parts[1]! >= 64 &&
      parts[1]! <= 127) {
    return 'Tailscale';
  }
  return adapter;
}

String uptimeWords(int seconds) {
  final days = seconds ~/ 86400, hours = seconds % 86400 ~/ 3600;
  if (days > 0) return 'Up $days d $hours h';
  final minutes = seconds % 3600 ~/ 60;
  return hours > 0 ? 'Up $hours h $minutes min' : 'Up $minutes min';
}

class _Ink {
  final Color page, raised, sunken, ink, ink2, ink3, clay, hot, line;
  const _Ink({
    required this.page,
    required this.raised,
    required this.sunken,
    required this.ink,
    required this.ink2,
    required this.ink3,
    required this.clay,
    required this.hot,
    required this.line,
  });

  static const light = _Ink(
    page: Color(0xfffaf8f3),
    raised: Color(0xfffffdfa),
    sunken: Color(0xffe4e0d7),
    ink: Color(0xff1f1e1b),
    ink2: Color(0xff5f5d57),
    ink3: Color(0xff7d7a72),
    clay: Color(0xffc96a4b),
    hot: Color(0xffb4372b),
    line: Color(0xff3a3834),
  );
  static const dark = _Ink(
    page: Color(0xff1c1b19),
    raised: Color(0xff2a2926),
    sunken: Color(0xff3c3a36),
    ink: Color(0xfff3f1ea),
    ink2: Color(0xffbebbb1),
    ink3: Color(0xff96938a),
    clay: Color(0xffe59c80),
    hot: Color(0xfff0958a),
    line: Color(0xffbebbb1),
  );
}

const _sans = 'Segoe UI Variable Text', _serif = 'Georgia';

ui.Paragraph _words(
  String text,
  Color color, {
  double size = 13,
  String family = _sans,
  FontWeight weight = FontWeight.w400,
  double width = 440,
  TextAlign align = TextAlign.left,
}) {
  final builder =
      ui.ParagraphBuilder(
          ui.ParagraphStyle(
            fontFamily: family,
            fontSize: size,
            fontWeight: weight,
            textAlign: align,
            maxLines: 1,
            ellipsis: '…',
          ),
        )
        ..pushStyle(
          ui.TextStyle(
            color: color,
            fontFeatures: const [ui.FontFeature.tabularFigures()],
          ),
        )
        ..addText(text);
  return builder.build()..layout(ui.ParagraphConstraints(width: width));
}

Path _across(double x, double y, double width) => Path()
  ..moveTo(x, y)
  ..lineTo(x + width, y);

/// A drawn bar: a pale stroke for the whole, a strong one for the part.
void _meter(
  Canvas canvas,
  _Ink ink,
  int seed,
  Rect where,
  double fraction, {
  Color? color,
}) {
  final y = where.center.dy;
  canvas.drawPath(
    Hand(seed, 0.7).line(_across(where.left, y, where.width), 5, taper: 0.5),
    Paint()..color = ink.sunken,
  );
  final part = fraction.clamp(0.0, 1.0) * where.width;
  if (part < 3) return;
  canvas.drawPath(
    Hand(seed, 0.7).line(_across(where.left, y, part), 5, taper: 0.5),
    Paint()..color = color ?? ink.clay,
  );
}

void _row(
  Canvas canvas,
  _Ink ink,
  int seed,
  double left,
  double width,
  double top,
  String label,
  String value,
  double? fraction, {
  bool hot = false,
}) {
  canvas.drawParagraph(_words(label, ink.ink3, size: 12), Offset(left, top));
  canvas.drawParagraph(
    _words(
      value,
      hot ? ink.hot : ink.ink,
      size: 14,
      weight: FontWeight.w600,
      width: width,
      align: TextAlign.right,
    ),
    Offset(left, top - 2),
  );
  if (fraction != null) {
    _meter(
      canvas,
      ink,
      seed,
      Rect.fromLTWH(left, top + 19, width, 8),
      fraction,
      color: hot ? ink.hot : null,
    );
  }
}

String _gib(int bytes) => (bytes / (1024 * 1024 * 1024)).toStringAsFixed(1);

/// Draws the screen's picture in Ember's hand-drawn style: 320 high and
/// [width] across, which is 480 for the small screen. A wider screen gets
/// longer bars and a longer chart, not larger letters.
void paintPanel(
  Canvas canvas,
  PanelData data, {
  required bool dark,
  required double width,
}) {
  final ink = dark ? _Ink.dark : _Ink.light;
  final reading = data.reading;
  // What a wider screen has to spare, shared between the two columns.
  final spare = (width - 480) / 2;
  canvas.drawRect(Rect.fromLTWH(0, 0, width, 320), Paint()..color = ink.page);

  // Head: the name, this computer, the time.
  canvas.drawParagraph(
    _words('Ember', ink.clay, size: 22, family: _serif, width: 80),
    const Offset(18, 10),
  );
  canvas.drawParagraph(
    _words(data.host, ink.ink2, size: 13, width: 230),
    const Offset(88, 19),
  );
  String two(int n) => n.toString().padLeft(2, '0');
  canvas.drawParagraph(
    _words(
      '${two(data.now.hour)}:${two(data.now.minute)}',
      ink.ink,
      size: 22,
      family: _serif,
      width: 120,
      align: TextAlign.right,
    ),
    Offset(width - 138, 10),
  );
  canvas.drawPath(
    Hand(11, 1.1).line(_across(16, 46, width - 32), 1.6),
    Paint()..color = ink.line.withValues(alpha: 0.55),
  );

  // Left: processor load, large, with the last two minutes drawn under it.
  canvas.drawParagraph(
    _words('Processor', ink.ink3, size: 12),
    const Offset(18, 56),
  );
  final load = reading.cpuLoad;
  final number = _words(
    load == null ? '–' : '${load.round()}',
    ink.ink,
    size: 58,
    family: _serif,
    width: 150,
  );
  canvas.drawParagraph(number, const Offset(16, 66));
  if (load != null) {
    canvas.drawParagraph(
      _words('%', ink.ink2, size: 22, family: _serif, width: 30),
      Offset(20 + number.maxIntrinsicWidth, 100),
    );
  }
  final chart = Rect.fromLTWH(18, 142, 214 + spare, 52);
  canvas.drawPath(
    Hand(12, 0.8).line(_across(chart.left, chart.bottom, chart.width), 1.3),
    Paint()..color = ink.ink3.withValues(alpha: 0.6),
  );
  final history = data.load.length > 60
      ? data.load.sublist(data.load.length - 60)
      : data.load;
  if (history.length > 1) {
    final path = Path();
    for (var i = 0; i < history.length; i++) {
      final x = chart.left + chart.width * i / 59;
      final y =
          chart.bottom -
          3 -
          (chart.height - 6) * history[i].clamp(0, 100) / 100;
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    canvas.drawPath(
      Hand(13, 0.6).line(path, 2.4, taper: 0.5),
      Paint()..color = ink.clay,
    );
  }

  // Right: the other readings, each with a drawn bar.
  var top = 58.0, seed = 20;
  void row(String label, String value, double? fraction, {bool hot = false}) {
    if (top > 170) return;
    _row(
      canvas,
      ink,
      seed++,
      258 + spare,
      204 + spare,
      top,
      label,
      value,
      fraction,
      hot: hot,
    );
    top += 36;
  }

  final hottest = reading.hottest;
  if (hottest != null) {
    row(
      'Temperature',
      '${hottest.round()} °C',
      hottest / 100,
      hot: hottest >= 85,
    );
  }
  final used = reading.memoryUsed;
  if (used != null) {
    final total = reading.memoryTotal!, free = reading.memoryFree!;
    row('Memory', '${_gib(total - free)} of ${_gib(total)} GB', used);
  }
  if (reading.gpus.isNotEmpty) {
    final gpu = reading.gpus.first;
    if (gpu.load != null) {
      row(
        'Graphics',
        gpu.celsius == null
            ? '${gpu.load} %'
            : '${gpu.load} %  ${gpu.celsius} °C',
        gpu.load! / 100,
      );
    }
  }
  final fans = reading.fans.where((f) => f.rpm > 0);
  if (fans.isNotEmpty) {
    final fastest = fans.map((f) => f.rpm).reduce(math.max);
    row('Fans', '$fastest rpm', fastest / 5000);
  }
  for (final drive in reading.drives) {
    row(
      'Drive ${drive.name}',
      '${(drive.used * 100).round()} % full',
      drive.used,
    );
  }

  // Foot: who is connected, how to reach this computer, how long it is up.
  final foot = Rect.fromLTWH(14, 208, width - 28, 98);
  final card = Hand(31, 1.4).shape(
    Path()..addRRect(RRect.fromRectAndRadius(foot, const Radius.circular(12))),
  );
  canvas.drawPath(card, Paint()..color = ink.raised);
  canvas.drawPath(
    Hand(32, 1.2).line(
      Path()
        ..addRRect(RRect.fromRectAndRadius(foot, const Radius.circular(12))),
      1.5,
      from: 0.62,
    ),
    Paint()..color = ink.line.withValues(alpha: 0.7),
  );
  // A small drawn dot: filled while someone is connected from afar.
  final dot = Hand(33, 0.5).shape(
    Path()..addOval(Rect.fromCircle(center: const Offset(36, 231), radius: 5)),
  );
  if (data.remote) {
    canvas.drawPath(dot, Paint()..color = ink.clay);
  } else {
    canvas.drawPath(
      dot,
      Paint()
        ..color = ink.ink3
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
  }
  canvas.drawParagraph(
    _words(
      data.presence,
      ink.ink,
      size: 15,
      weight: FontWeight.w600,
      width: width - 80,
    ),
    const Offset(50, 221),
  );
  final addresses = data.addresses.take(2).toList();
  canvas.drawParagraph(
    _words(
      addresses.isEmpty
          ? 'No network address'
          : addresses.map((a) => '${a.name} ${a.address}').join('   '),
      ink.ink2,
      size: 13,
      width: width - 56,
    ),
    const Offset(30, 249),
  );
  final uptime = reading.uptimeSeconds;
  final date =
      '${const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][data.now.weekday - 1]} '
      '${data.now.day} '
      '${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][data.now.month - 1]}';
  canvas.drawParagraph(
    _words(
      uptime == null ? date : '$date   ${uptimeWords(uptime)}',
      ink.ink3,
      size: 12,
      width: width - 56,
    ),
    const Offset(30, 275),
  );
}

/// The picture as [width] by [height] pixels of red, green, blue and
/// alpha. Drawn straight into a recorder, so it needs no window on any
/// monitor. A larger screen gets the same drawing, scaled up.
Future<Uint8List> renderPanel(
  PanelData data, {
  required bool dark,
  required int width,
  required int height,
}) async {
  final recorder = ui.PictureRecorder();
  final scale = height / 320;
  final canvas = Canvas(
    recorder,
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
  )..scale(scale);
  paintPanel(canvas, data, dark: dark, width: width / scale);
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  picture.dispose();
  try {
    final bytes = await image.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    );
    if (bytes == null) throw StateError('The picture could not be read back');
    return bytes.buffer.asUint8List();
  } finally {
    image.dispose();
  }
}

/// The same picture inside the app, as a preview, in the shape of the
/// screen it is for: [aspect] is that screen's width over its height.
class PanelPreview extends StatelessWidget {
  final PanelData data;
  final bool dark;
  final double aspect;
  const PanelPreview({
    super.key,
    required this.data,
    required this.dark,
    required this.aspect,
  });

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: aspect,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: CustomPaint(painter: _PanelPainter(data, dark, aspect)),
    ),
  );
}

class _PanelPainter extends CustomPainter {
  final PanelData data;
  final bool dark;
  final double aspect;
  _PanelPainter(this.data, this.dark, this.aspect);

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(size.height / 320);
    paintPanel(canvas, data, dark: dark, width: 320 * aspect);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PanelPainter old) =>
      old.data != data || old.dark != dark || old.aspect != aspect;
}
