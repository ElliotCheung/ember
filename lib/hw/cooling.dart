import 'dart:typed_data';

import 'firmware.dart';
import 'raw.dart';

// Fans and processor power, done the way Intel's own NUC Software Studio
// service does them: the firmware hands out its presets over WMI, and
// Intel's NUC Performance Driver puts one of them into the embedded
// controller or the processor. Ember only ever sends a preset the firmware
// itself supplied, unchanged. It has no custom fan curve and no fixed fan
// speed.

abstract final class Wmi {
  static const capability = 'PlatformCapabilityReport';
  static const profileReport = 'PlatformConfigurationProfileReport';
  static const accessV1 = 'PlatformConfigurationAccessV1';
}

/// Requests to Intel's NUC Performance Driver.
abstract final class Ioctl {
  static const readPowerLimit = 0x9C406010;
  static const writePowerLimit = 0x9C40A014;
  static const writeFanTable21 = 0x9C40A018;
  static const writeFanTable22 = 0x9C40A01C;
  static const readFanTable = 0x9C406020;
  static const readFanSpeed = 0x9C406024;
  static const readTemperatures = 0x9C406048;
}

/// Which generation of embedded controller the firmware reports. It decides
/// the layout of the fan table and which driver request carries it.
enum EcKind { nuc21, nuc22, nuc23, bc, element, unknown }

String ecName(EcKind kind) => switch (kind) {
  EcKind.nuc21 => '2021 layout',
  EcKind.nuc22 => '2022 layout',
  EcKind.nuc23 => '2023 layout',
  EcKind.bc => 'Beast Canyon layout',
  EcKind.element => 'NUC Element layout',
  EcKind.unknown => 'not recognised',
};

const featureNames = [
  'Chassis lights',
  'Keyboard light, one colour',
  'Keyboard light, per key',
  'Light bar, one colour',
  'Light bar, many colours',
  'Processor power modes',
  'Graphics power modes',
  'Fan modes',
  'System monitor',
  'Display settings',
  'Windows key lock',
  'Fn key lock',
  'Number pad',
  'On-screen display key',
  'Wake and sleep settings',
  'Presence sensing',
];

class Feature {
  final String name;
  final bool supported;
  final int interfaces, priority;
  const Feature(this.name, this.supported, this.interfaces, this.priority);
}

const fanModeNames = [
  'Quiet',
  'Balanced',
  'Cool',
  'Custom',
  'Fixed',
  'Fanless',
];

String fanModeName(int mode) =>
    mode >= 0 && mode < fanModeNames.length ? fanModeNames[mode] : 'Mode $mode';

const fanModeNotes = [
  'Fans stay slow until the computer is properly warm',
  'The firmware\'s everyday setting',
  'Fans speed up early to keep temperatures low',
];

const _fanTypes = [
  '',
  'Processor fan',
  'Graphics fan',
  'System fan 1',
  'System fan 2',
  'Pump',
  '',
  'Processor fan 2',
];

class FanReading {
  final int type, rpm;
  const FanReading(this.type, this.rpm);
  String get name => type < _fanTypes.length && _fanTypes[type].isNotEmpty
      ? _fanTypes[type]
      : 'Fan';
}

/// One power preset from the firmware: sustained and burst power in watts
/// and how long a burst may last, in seconds.
class PowerProfile {
  final String name;
  final int pl1, pl2, tau;

  /// The one the BIOS is set to start with.
  final bool biosDefault;
  const PowerProfile(this.name, this.pl1, this.pl2, this.tau, this.biosDefault);

  String get label => switch (name.toUpperCase()) {
    'MAX PERFORMANCE' => 'Max performance',
    'BALANCED' => 'Balanced',
    'LOW POWER' => 'Low power',
    _ => name,
  };
}

/// The processor's power limit as it stands now.
class PowerLimit {
  final int raw;
  const PowerLimit(this.raw);

  int get pl1 => (raw & _pl1Mask) >>> 3;
  int get pl2 => ((raw & _pl2Mask) >>> 32) >>> 3;
  int get tauCode => (raw & _tauMask) >>> 17;

  /// Seconds, or null when the processor holds a value outside the table.
  int? get tau {
    for (final entry in tauCodes.entries) {
      if (entry.value == tauCode) return entry.key;
    }
    return null;
  }

  /// Set by firmware: the limit cannot be changed until the next restart.
  bool get locked => raw & (1 << 63) != 0;

  bool matches(PowerProfile profile) =>
      pl1 == profile.pl1 &&
      pl2 == profile.pl2 &&
      tauCode == (tauCodes[profile.tau] ?? _tauFallback);
}

const _pl1Mask = 0x3FFF;
const _pl2Mask = 0x3FFF00000000;
const _tauMask = 0xFE0000;
const _tauFallback = 14;

/// Burst duration in seconds to the processor's encoding of it.
const tauCodes = <int, int>{
  1: 10, 2: 11, 3: 75, 4: 12, 5: 43, 6: 76, 7: 108, 8: 13, 10: 45, //
  12: 77, 14: 109, 16: 14, 20: 46, 24: 78, 28: 110, 32: 15, 40: 47, //
  48: 79, 56: 111, 64: 16, 80: 48, 96: 80, 112: 112, 128: 17, 160: 49, //
  192: 81, 224: 113,
};

/// The limit to write for [profile], keeping every other bit of [current].
int powerLimitFor(int current, PowerProfile profile) {
  var value = (current & ~_pl1Mask) | (profile.pl1 << 3);
  value = (value & ~_pl2Mask) | (profile.pl2 << 35);
  final code = tauCodes[profile.tau] ?? _tauFallback;
  return (value & ~_tauMask) | (code << 17);
}

/// Everything the Cooling page shows, read in one pass.
class CoolingState {
  final Uint8List capability;
  final List<Feature> features;
  final EcKind ec;

  final Uint8List fanCapability;
  final int fanCount, modeMask;

  /// The fan mode chosen in the BIOS; null when the firmware did not say.
  final int? biosMode;

  /// A newer firmware layout with one mode per fan, which Ember only reads.
  final bool perFanLayout;

  /// The firmware's own table for each mode it supports, ninety bytes each.
  final Map<int, Uint8List> presets;

  /// The table the embedded controller is using now.
  final Uint8List? table;

  /// The mode whose preset equals that table, when one does.
  final int? activeMode;

  /// Someone has pinned a fan to a fixed speed (Ember never does).
  final bool fixedSpeed;

  final List<FanReading> fans;

  /// Graphics card, processor and built-in graphics, in degrees Celsius, as
  /// the embedded controller measures them.
  final ({int dgpu, int cpu, int igpu})? temperatures;

  final List<PowerProfile> profiles;
  final PowerLimit? limit;

  final bool driverPresent, elevated;

  /// What could not be read, by area, in plain words.
  final Map<String, String> problems;

  const CoolingState({
    required this.capability,
    required this.features,
    required this.ec,
    required this.fanCapability,
    required this.fanCount,
    required this.modeMask,
    required this.biosMode,
    required this.perFanLayout,
    required this.presets,
    required this.table,
    required this.activeMode,
    required this.fixedSpeed,
    required this.fans,
    required this.temperatures,
    required this.profiles,
    required this.limit,
    required this.driverPresent,
    required this.elevated,
    required this.problems,
  });

  List<int> get modes => [
    for (var mode = 0; mode < 3; mode++)
      if (modeMask & (1 << mode) != 0) mode,
  ];

  PowerProfile? get activeProfile {
    final now = limit;
    if (now == null) return null;
    for (final profile in profiles) {
      if (now.matches(profile)) return profile;
    }
    return null;
  }

  /// Why a fan mode cannot be applied here, or null when it can.
  String? get fanBlock {
    if (modes.isEmpty) return 'The firmware offers no fan modes here';
    if (!elevated) return 'Fan modes need Ember to run as administrator';
    if (!driverPresent) {
      return 'Fan modes need the Intel NUC Performance Driver, which is not '
          'installed or not running';
    }
    if (perFanLayout) {
      return 'This firmware keeps a separate mode for each fan, which Ember '
          'can show but does not change yet';
    }
    return switch (ec) {
      EcKind.nuc21 || EcKind.nuc22 => null,
      EcKind.nuc23 =>
        'This controller takes fan modes in a newer form, which Ember can '
            'show but does not change yet',
      _ => 'Ember does not recognise this fan controller, so it only reads',
    };
  }

  /// Why a power mode cannot be applied here, or null when it can.
  String? get powerBlock {
    if (profiles.isEmpty) return 'The firmware offers no power modes here';
    if (!elevated) return 'Power modes need Ember to run as administrator';
    if (!driverPresent) {
      return 'Power modes need the Intel NUC Performance Driver, which is '
          'not installed or not running';
    }
    final now = limit;
    if (now == null) return 'The current power limit could not be read';
    if (now.locked) {
      return 'The firmware has locked the power limit until the next restart';
    }
    return null;
  }
}

EcKind ecKindOf(String bios, Uint8List? capability) {
  if (bios.contains('EBTGL') || bios.contains('HBADL')) return EcKind.nuc21;
  if (bios.contains('BCTGL')) return EcKind.bc;
  if (capability == null || capability.length < 54 || capability[0] != 0) {
    return EcKind.unknown;
  }
  final flags = capability[1];
  final bit0 = flags & 1 != 0, bit1 = flags & 2 != 0, bit2 = flags & 4 != 0;
  if (bit0 && bit1) return EcKind.nuc23;
  if (bit0) return EcKind.nuc22;
  if (!bit1) return EcKind.nuc21;
  if (bit2) return EcKind.element;
  return EcKind.unknown;
}

List<Feature> featuresOf(Uint8List? capability) {
  if (capability == null || capability.length < 51 || capability[0] != 0) {
    return const [];
  }
  return [
    for (var i = 0; i < featureNames.length; i++)
      Feature(
        featureNames[i],
        capability[3 + 3 * i] & 0x80 != 0,
        capability[4 + 3 * i],
        capability[5 + 3 * i],
      ),
  ];
}

/// Asks the newer method first and the older one when that gives nothing,
/// as Intel's service does.
Uint8List? _report(RawHw hw, List<int> command, {bool profileFirst = false}) {
  final order = profileFirst
      ? const [Wmi.profileReport, Wmi.accessV1]
      : const [Wmi.accessV1, Wmi.profileReport];
  for (final method in order) {
    final answer = firmwareTry(hw, method, command);
    if (answer != null) return answer;
  }
  return null;
}

List<PowerProfile> powerProfilesOf(Uint8List? report) {
  if (report == null || report.length < 4 || report.length > 256) {
    return const [];
  }
  if (report[0] != 0) return const [];
  final count = report[3];
  final profiles = <PowerProfile>[];
  for (var at = 4; at < count * 35 + 3 && at + 35 <= report.length; at += 35) {
    final name = String.fromCharCodes([
      for (final c in report.sublist(at, at + 31))
        if (c > 2 && c < 0x7f && c != 0x3f) c,
    ]).replaceAll('ENABLED', '').trimRight();
    if (name.isEmpty) continue;
    profiles.add(
      PowerProfile(
        name,
        report[at + 32],
        report[at + 33],
        report[at + 34],
        report[at] == 0x80,
      ),
    );
  }
  if (profiles.length > 1 &&
      profiles.every(
        (p) =>
            p.name == profiles.first.name &&
            p.pl1 == profiles.first.pl1 &&
            p.pl2 == profiles.first.pl2 &&
            p.tau == profiles.first.tau,
      )) {
    return [profiles.first];
  }
  return profiles;
}

/// The controller's table laid out like a preset's fan records, so the two
/// can be compared: fan `i` starts at `14 * i`.
Uint8List? _records(EcKind ec, Uint8List? table) {
  if (table == null) return null;
  return switch (ec) {
    EcKind.nuc21 when table.length > 17 => Uint8List.fromList([
      ...table.sublist(0, 14),
      ...table.sublist(17),
    ]),
    EcKind.nuc22 => table,
    _ => null,
  };
}

/// Whether the controller is running [preset]: the twelve curve bytes of
/// every fan agree.
bool tableMatches(EcKind ec, Uint8List? table, Uint8List preset, int fans) {
  final records = _records(ec, table);
  if (records == null || fans <= 0) return false;
  for (var fan = 0; fan < fans; fan++) {
    for (var i = 0; i < 12; i++) {
      final a = 14 * fan + i, b = 3 + 14 * fan + i;
      if (a >= records.length || b >= preset.length) return false;
      if (records[a] != preset[b]) return false;
    }
  }
  return true;
}

/// Fan types and speeds from the driver; empty when [ec] is not one Ember
/// knows how to ask.
List<FanReading> readFans(RawHw hw, EcKind ec) {
  final section = switch (ec) {
    EcKind.nuc21 || EcKind.bc => 1,
    EcKind.nuc22 || EcKind.nuc23 => 2,
    _ => 0,
  };
  if (section == 0) return const [];
  var data = hw.driverIo(Ioctl.readFanSpeed, [section]);
  if (data.length < 18) return const [];
  if (ec == EcKind.bc) data = Uint8List.fromList([...data.sublist(1), 0]);
  return [
    for (var i = 0; i < 6; i++)
      if (data[3 * i] != 0 && data[3 * i] < 6)
        FanReading(data[3 * i], (data[3 * i + 1] << 8) | data[3 * i + 2]),
  ];
}

int _u64(Uint8List bytes) =>
    ByteData.sublistView(bytes).getUint64(0, Endian.little);

Uint8List _bytes64(int value) {
  final data = ByteData(8)..setUint64(0, value, Endian.little);
  return data.buffer.asUint8List();
}

/// Reads the whole cooling picture. Never throws: what could not be read is
/// named in [CoolingState.problems].
CoolingState readCooling(RawHw hw, void _) {
  final problems = <String, String>{};
  T? attempt<T>(String area, T Function() read) {
    try {
      return read();
    } on HwException catch (error) {
      problems.putIfAbsent(area, () => error.toString());
      return null;
    }
  }

  final bios = attempt('system', hw.systemInfo)?['bios'] ?? '';
  final capability = firmwareTry(hw, Wmi.capability, [1, 0, 0, 0]);
  if (capability == null) {
    problems['firmware'] =
        'This computer does not answer as an Intel NUC with performance '
        'settings';
  }
  final ec = ecKindOf(bios, capability);

  final fanCapability = _report(hw, [2, 1, 0, 0]);
  final fanOk =
      fanCapability != null &&
      fanCapability.length >= 6 &&
      fanCapability[0] == 0;
  final fanCount = fanOk ? fanCapability[3] : 0;
  final modeMask = fanOk ? fanCapability[4] : 0;
  final perFan = fanOk && fanCapability[1] == 2 && fanCapability[2] == 1;
  final presets = <int, Uint8List>{};
  if (fanOk && !perFan) {
    for (var mode = 0; mode < 4; mode++) {
      if (modeMask & (1 << mode) == 0) continue;
      final preset = _report(hw, [2, 2, mode, 0]);
      if (preset != null && preset.length >= 90 && preset[0] == 0) {
        presets[mode] = Uint8List.fromList(preset.sublist(0, 90));
      }
    }
  }

  final profiles = powerProfilesOf(
    _report(hw, [1, 0, 0, 0], profileFirst: true),
  );

  final driver = hw.driverPresent;
  Uint8List? table;
  var fans = const <FanReading>[];
  ({int dgpu, int cpu, int igpu})? temperatures;
  PowerLimit? limit;
  if (driver) {
    table = attempt('fans', () => hw.driverIo(Ioctl.readFanTable));
    fans = attempt('fans', () => readFans(hw, ec)) ?? const [];
    if (ec == EcKind.nuc22 || ec == EcKind.nuc23) {
      final t = attempt('fans', () => hw.driverIo(Ioctl.readTemperatures));
      if (t != null && t.length >= 3) {
        temperatures = (dgpu: t[0], cpu: t[1], igpu: t[2]);
      }
    }
    final raw = attempt('power', () => hw.driverIo(Ioctl.readPowerLimit));
    if (raw != null && raw.length >= 8) limit = PowerLimit(_u64(raw));
  }

  int? active;
  for (final entry in presets.entries) {
    if (tableMatches(ec, table, entry.value, fanCount)) active = entry.key;
  }
  final fixed = switch (ec) {
    EcKind.nuc21 => table != null && table.length > 13 && table[12] == 1,
    EcKind.nuc22 => table != null && table.length > 12 && table[12] & 0x80 != 0,
    _ => false,
  };

  return CoolingState(
    capability: capability ?? Uint8List(0),
    features: featuresOf(capability),
    ec: ec,
    fanCapability: fanCapability ?? Uint8List(0),
    fanCount: fanCount,
    modeMask: modeMask,
    biosMode: fanOk ? fanCapability[5] : null,
    perFanLayout: perFan,
    presets: presets,
    table: table,
    activeMode: active,
    fixedSpeed: fixed,
    fans: fans,
    temperatures: temperatures,
    profiles: profiles,
    limit: limit,
    driverPresent: driver,
    elevated: hw.elevated,
    problems: problems,
  );
}

/// Applies one of the firmware's own fan modes: its ninety-byte preset goes
/// to the controller unchanged. Returns the state read afterwards.
CoolingState setFanMode(RawHw hw, int mode) {
  final before = readCooling(hw, null);
  final block = before.fanBlock;
  if (block != null) throw HwException(block);
  final preset = before.presets[mode];
  if (mode < 0 || mode > 2 || !before.modes.contains(mode) || preset == null) {
    throw HwException(
      'The firmware did not supply a ${fanModeName(mode)} preset',
    );
  }
  if (preset.length != 90 || preset[0] != 0) {
    throw const HwException('The firmware preset is not in the expected form');
  }
  final code = before.ec == EcKind.nuc21
      ? Ioctl.writeFanTable21
      : Ioctl.writeFanTable22;
  hw.driverIo(code, preset);
  return readCooling(hw, null);
}

/// Applies one of the firmware's own power modes: its sustained power,
/// burst power and burst time go into the processor's limit, and every
/// other bit of that limit stays as it was. Returns the state read
/// afterwards.
CoolingState applyPowerProfile(RawHw hw, String name) {
  final before = readCooling(hw, null);
  final block = before.powerBlock;
  if (block != null) throw HwException(block);
  final profile = before.profiles.where((p) => p.name == name).firstOrNull;
  if (profile == null) {
    throw HwException('The firmware no longer lists "$name"');
  }
  // The firmware's presets on these machines sit well inside this range; a
  // value outside it means the answer was not read correctly.
  if (profile.pl1 < 5 ||
      profile.pl1 > 200 ||
      profile.pl2 < profile.pl1 ||
      profile.pl2 > 250) {
    throw HwException(
      'The firmware lists ${profile.pl1} W and ${profile.pl2} W for '
      '"${profile.label}", which does not look right, so nothing was changed',
    );
  }
  final value = powerLimitFor(before.limit!.raw, profile);
  hw.driverIo(Ioctl.writePowerLimit, _bytes64(value));
  final after = readCooling(hw, null);
  if (after.limit == null || !after.limit!.matches(profile)) {
    throw const HwException(
      'The driver accepted the change, but the processor reads back a '
      'different limit',
    );
  }
  return after;
}
