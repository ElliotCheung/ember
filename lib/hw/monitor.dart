import 'cooling.dart';
import 'raw.dart';

class DriveUse {
  final String name;
  final int total, free;
  const DriveUse(this.name, this.total, this.free);
  double get used => total == 0 ? 0 : (total - free) / total;
}

class GpuUse {
  final String name;
  final int? celsius, load, memoryTotal, memoryUsed, fanPercent;
  final double? watts;
  const GpuUse(
    this.name, {
    this.celsius,
    this.load,
    this.memoryTotal,
    this.memoryUsed,
    this.fanPercent,
    this.watts,
  });
}

/// One reading of the monitor: what Windows and the graphics driver report,
/// plus fans and controller temperatures when the Intel driver is there.
class Reading {
  final double? cpuLoad;
  final int? memoryTotal, memoryFree, uptimeSeconds;
  final List<DriveUse> drives;
  final List<GpuUse> gpus;

  /// The warmest ACPI thermal zone, in degrees Celsius.
  final double? zone;
  final List<FanReading> fans;
  final ({int dgpu, int cpu, int igpu})? temperatures;

  const Reading({
    this.cpuLoad,
    this.memoryTotal,
    this.memoryFree,
    this.uptimeSeconds,
    this.drives = const [],
    this.gpus = const [],
    this.zone,
    this.fans = const [],
    this.temperatures,
  });

  /// Nothing at all could be read: Windows itself did not answer.
  bool get empty =>
      cpuLoad == null &&
      memoryTotal == null &&
      uptimeSeconds == null &&
      drives.isEmpty &&
      gpus.isEmpty &&
      zone == null &&
      fans.isEmpty &&
      temperatures == null;

  /// The warmest temperature in this reading, from whatever could be read:
  /// the controller's own sensors, the graphics card, Windows' thermal
  /// zones. Null when nothing reported one.
  double? get hottest {
    final all = <double>[
      if (temperatures != null) ...[
        temperatures!.cpu.toDouble(),
        temperatures!.dgpu.toDouble(),
        temperatures!.igpu.toDouble(),
      ],
      for (final gpu in gpus)
        if (gpu.celsius != null) gpu.celsius!.toDouble(),
      ?zone,
    ].where((c) => c > 0 && c < 130);
    return all.isEmpty ? null : all.reduce((a, b) => a > b ? a : b);
  }

  double? get memoryUsed {
    final total = memoryTotal, free = memoryFree;
    if (total == null || free == null || total == 0) return null;
    return (total - free) / total;
  }
}

/// How long the computer has been running: "3 d 4 h", "2 h 5 min", "2 min".
String uptimeWords(int seconds) {
  final days = seconds ~/ 86400, hours = seconds % 86400 ~/ 3600;
  if (days > 0) return '$days d $hours h';
  final minutes = seconds % 3600 ~/ 60;
  return hours > 0 ? '$hours h $minutes min' : '$minutes min';
}

int? _int(dynamic value) => value is num ? value.round() : null;
double? _double(dynamic value) => value is num ? value.toDouble() : null;

/// Takes one reading. [ec] says how to ask the driver for fans, and is
/// `unknown` when the driver should be left alone.
Reading readMonitor(RawHw hw, EcKind ec) {
  final Map<String, dynamic> sample;
  try {
    sample = hw.sample();
  } on HwException {
    return const Reading();
  }
  double? zone;
  for (final z in (sample['zones'] as List? ?? const [])) {
    final celsius = _double((z as Map)['celsius']);
    if (celsius != null && celsius > 0 && celsius < 130) {
      if (zone == null || celsius > zone) zone = celsius;
    }
  }
  var fans = const <FanReading>[];
  ({int dgpu, int cpu, int igpu})? temperatures;
  if (ec != EcKind.unknown && ec != EcKind.element) {
    try {
      fans = readFans(hw, ec);
      if (ec == EcKind.nuc22 || ec == EcKind.nuc23) {
        final t = hw.driverIo(Ioctl.readTemperatures);
        if (t.length >= 3) temperatures = (dgpu: t[0], cpu: t[1], igpu: t[2]);
      }
    } on HwException {
      // No driver, or not an administrator: the rest of the monitor stands.
    }
  }
  return Reading(
    cpuLoad: _double(sample['cpuLoad']),
    memoryTotal: _int(sample['memoryTotal']),
    memoryFree: _int(sample['memoryFree']),
    uptimeSeconds: _int(sample['uptimeSeconds']),
    drives: [
      for (final d in (sample['drives'] as List? ?? const []))
        DriveUse(
          '${(d as Map)['name']}',
          _int(d['total']) ?? 0,
          _int(d['free']) ?? 0,
        ),
    ],
    gpus: [
      for (final g in (sample['gpus'] as List? ?? const []))
        GpuUse(
          '${(g as Map)['name'] ?? 'Graphics card'}',
          celsius: _int(g['celsius']),
          load: _int(g['load']),
          memoryTotal: _int(g['memoryTotal']),
          memoryUsed: _int(g['memoryUsed']),
          fanPercent: _int(g['fanPercent']),
          watts: _double(g['watts']),
        ),
    ],
    zone: zone,
    fans: fans,
    temperatures: temperatures,
  );
}
