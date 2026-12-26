import 'dart:typed_data';

import 'firmware.dart';
import 'raw.dart';

// Fans and processor power, done the way Intel's own NUC Software Studio
// service does them: the firmware hands out its presets over WMI, and
// Intel's NUC Performance Driver puts one of them into the embedded
// controller or the processor. Ember only ever sends a preset the firmware
// itself supplied. A fan mode sends it unchanged. A fan level sends it with
// one thing changed, each fan's hold byte, which tells the controller to
// run that fan at a share of full speed instead of following the curve.
// There is no custom fan curve.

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

/// Whether [type] is a fan there is a name for.
bool _isFan(int type) => type < _fanTypes.length && _fanTypes[type].isNotEmpty;

class FanReading {
  final int type, rpm;
  const FanReading(this.type, this.rpm);
  String get name => _isFan(type) ? _fanTypes[type] : 'Fan';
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

  /// At least one fan is held at a fixed level instead of following its
  /// curve.
  final bool fixedSpeed;

  /// The level in percent when every fan is held at the same one.
  final int? fanLevel;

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
    required this.fanLevel,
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

  /// The mode the fans go back to when a held level is let go: the one
  /// whose curve is loaded now, else the BIOS choice, else Balanced.
  int? get restMode {
    for (final mode in [activeMode, biosMode, 1, 0, 2]) {
      if (mode != null && modes.contains(mode) && presets[mode] != null) {
        return mode;
      }
    }
    return null;
  }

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

/// A fan mode that was chosen in Ember and read back from the controller:
/// which one, and the firmware's own preset for it at the time.
class FanChoice {
  final int mode;

  /// The preset's ninety bytes, written out.
  final String preset;
  const FanChoice(this.mode, this.preset);

  /// The mode [state] is running, or null when it runs none.
  static FanChoice? running(CoolingState state) {
    final mode = state.activeMode;
    final preset = mode == null ? null : state.presets[mode];
    return mode == null || preset == null || state.fixedSpeed
        ? null
        : FanChoice(mode, hex(preset));
  }

  String get label => fanModeName(mode);

  /// Whether the firmware still offers this mode with the same preset.
  bool listedBy(CoolingState state) {
    final now = state.presets[mode];
    return now != null && state.modes.contains(mode) && hex(now) == preset;
  }
}

/// A power preset that was chosen in Ember and read back from the
/// processor: its name and the figures the firmware gave for it then.
class PowerChoice {
  final String name;
  final int pl1, pl2, tau;
  const PowerChoice(this.name, this.pl1, this.pl2, this.tau);

  static PowerChoice? running(CoolingState state) {
    final now = state.activeProfile;
    return now == null
        ? null
        : PowerChoice(now.name, now.pl1, now.pl2, now.tau);
  }

  String get label => PowerProfile(name, pl1, pl2, tau, false).label;

  /// [label] so that it reads as power in the middle of a sentence:
  /// "Balanced power", but "Low power".
  String get phrase =>
      RegExp(r'(power|performance)$').hasMatch(label) ? label : '$label power';

  bool same(PowerProfile? other) =>
      other != null &&
      other.name == name &&
      other.pl1 == pl1 &&
      other.pl2 == pl2 &&
      other.tau == tau;

  /// Whether the firmware still lists this preset with the same figures.
  bool listedBy(CoolingState state) =>
      same(state.profiles.where((p) => p.name == name).firstOrNull);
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

/// One fan's entry in the controller's table.
class FanRecord {
  /// The twelve bytes of its curve, as a preset carries them.
  final Uint8List curve;

  /// The fan is held at one level instead of following the curve.
  final bool held;

  /// That level in percent; meaningful only while [held].
  final int percent;
  const FanRecord(this.curve, {required this.held, required this.percent});
}

/// The controller's table, fan by fan.
///
/// The layouts are the ones Intel's driver itself uses when it stores a
/// table (read from the driver, not from the old service, whose own reading
/// of them was only right for the first fan or two). 2021 controllers keep
/// "held" and its level in two bytes after the curve, with a longer gap
/// after the first fan; 2022 controllers keep both in one byte and space
/// the fans sixteen bytes apart.
List<FanRecord> fanRecords(EcKind ec, Uint8List? table, int fans) {
  if (table == null || fans <= 0 || fans > 6) return const [];
  final out = <FanRecord>[];
  for (var fan = 0; fan < fans; fan++) {
    final int at;
    final bool held;
    final int percent;
    switch (ec) {
      case EcKind.nuc21:
        at = fan == 0 ? 0 : 17 + 15 * (fan - 1);
        if (at + 14 > table.length) return const [];
        held = table[at + 12] == 1;
        percent = table[at + 13];
      case EcKind.nuc22:
        at = 16 * fan;
        if (at + 14 > table.length) return const [];
        held = table[at + 12] & 0x80 != 0;
        percent = table[at + 12] & 0x7f;
      default:
        return const [];
    }
    out.add(
      FanRecord(
        Uint8List.sublistView(table, at, at + 12),
        held: held,
        percent: percent,
      ),
    );
  }
  return out;
}

/// Whether the controller is running [preset]: the twelve curve bytes of
/// every fan agree.
bool tableMatches(EcKind ec, Uint8List? table, Uint8List preset, int fans) {
  final records = fanRecords(ec, table, fans);
  if (records.isEmpty) return false;
  for (var fan = 0; fan < records.length; fan++) {
    for (var i = 0; i < 12; i++) {
      final b = 3 + 14 * fan + i;
      if (b >= preset.length) return false;
      if (records[fan].curve[i] != preset[b]) return false;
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
      if (_isFan(data[3 * i]))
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

  final standing = _standing(ec, table, presets, fanCount);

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
    activeMode: standing.mode,
    fixedSpeed: standing.held,
    fanLevel: standing.level,
    fans: fans,
    temperatures: temperatures,
    profiles: profiles,
    limit: limit,
    driverPresent: driver,
    elevated: hw.elevated,
    problems: problems,
  );
}

/// What the controller's [table] says the fans are doing: the mode whose
/// preset it holds, whether any fan is held, and the level when every fan
/// is held at the same one.
({int? mode, bool held, int? level}) _standing(
  EcKind ec,
  Uint8List? table,
  Map<int, Uint8List> presets,
  int fanCount,
) {
  int? active;
  for (final entry in presets.entries) {
    if (tableMatches(ec, table, entry.value, fanCount)) active = entry.key;
  }
  final records = fanRecords(ec, table, fanCount);
  final held = [
    for (final record in records)
      if (record.held) record.percent,
  ];
  return (
    mode: active,
    held: held.isNotEmpty,
    level:
        held.isNotEmpty &&
            held.length == records.length &&
            held.every((p) => p == held.first)
        ? held.first
        : null,
  );
}

/// [state] with the fan table read again and nothing else: one request to
/// the driver, for a window that only follows what another one sets.
CoolingState rereadFanTable(RawHw hw, CoolingState state) {
  if (!state.driverPresent || !state.elevated) return state;
  final table = hw.driverIo(Ioctl.readFanTable);
  final now = _standing(state.ec, table, state.presets, state.fanCount);
  return CoolingState(
    capability: state.capability,
    features: state.features,
    ec: state.ec,
    fanCapability: state.fanCapability,
    fanCount: state.fanCount,
    modeMask: state.modeMask,
    biosMode: state.biosMode,
    perFanLayout: state.perFanLayout,
    presets: state.presets,
    table: table,
    activeMode: now.mode,
    fixedSpeed: now.held,
    fanLevel: now.level,
    fans: state.fans,
    temperatures: state.temperatures,
    profiles: state.profiles,
    limit: state.limit,
    driverPresent: state.driverPresent,
    elevated: state.elevated,
    problems: state.problems,
  );
}

Uint8List _presetFor(CoolingState state, int? mode) {
  final preset = mode == null ? null : state.presets[mode];
  if (mode == null ||
      mode < 0 ||
      mode > 2 ||
      !state.modes.contains(mode) ||
      preset == null) {
    throw HwException(
      mode == null
          ? 'The firmware did not supply a fan preset'
          : 'The firmware did not supply a ${fanModeName(mode)} preset',
    );
  }
  if (preset.length != 90 || preset[0] != 0) {
    throw const HwException('The firmware preset is not in the expected form');
  }
  return preset;
}

int _tableCode(EcKind ec) =>
    ec == EcKind.nuc21 ? Ioctl.writeFanTable21 : Ioctl.writeFanTable22;

/// Applies one of the firmware's own fan modes: its ninety-byte preset goes
/// to the controller unchanged, which also lets go of a held level. Returns
/// the state read afterwards.
CoolingState setFanMode(RawHw hw, int mode) {
  final before = readCooling(hw, null);
  final block = before.fanBlock;
  if (block != null) throw HwException(block);
  hw.driverIo(_tableCode(before.ec), _presetFor(before, mode));
  return readCooling(hw, null);
}

/// [setFanMode] for a mode that was chosen in an earlier run: only when the
/// firmware still supplies the very preset that was read back then.
CoolingState putFanModeBack(RawHw hw, FanChoice choice) {
  if (!choice.listedBy(readCooling(hw, null))) {
    throw HwException(
      'The firmware no longer lists ${choice.label} as it was when you chose '
      'it, so nothing was changed',
    );
  }
  return setFanMode(hw, choice.mode);
}

/// The lowest and highest level Ember will hold the fans at. Intel's own
/// software took 1 to 99; below the floor a busy NUC has too little air.
const fanLevelFloor = 30, fanLevelCeiling = 99;

/// Holds every fan at [percent], whatever the temperature.
///
/// The request is the same one a fan mode uses: the firmware's preset for
/// the mode in use, with each fan's "hold" bit set and the level beside it.
/// The curve itself is not changed, so letting go is choosing a mode.
/// Returns the state read afterwards, and fails when the controller does
/// not report the level back.
CoolingState setFanLevel(RawHw hw, int percent) {
  final before = readCooling(hw, null);
  final block = before.fanBlock;
  if (block != null) throw HwException(block);
  if (percent < fanLevelFloor || percent > fanLevelCeiling) {
    throw const HwException(
      'Ember holds the fans between $fanLevelFloor and $fanLevelCeiling '
      'percent',
    );
  }
  if (before.fanCount < 1 || before.fanCount > 6) {
    throw const HwException('The firmware did not say how many fans there are');
  }
  final table = Uint8List.fromList(_presetFor(before, before.restMode));
  for (var fan = 0; fan < before.fanCount; fan++) {
    table[3 + 14 * fan + 12] = 0x80 | percent;
  }
  hw.driverIo(_tableCode(before.ec), table);
  final after = readCooling(hw, null);
  if (after.fanLevel != percent) {
    throw const HwException(
      'The fan controller did not report the level back, so treat the fans '
      'as automatic and check their speed',
    );
  }
  return after;
}

/// Lets go of a held level: the fans follow the firmware's curve again.
CoolingState releaseFanLevel(RawHw hw, void _) {
  final before = readCooling(hw, null);
  final block = before.fanBlock;
  if (block != null) throw HwException(block);
  hw.driverIo(_tableCode(before.ec), _presetFor(before, before.restMode));
  final after = readCooling(hw, null);
  if (after.fixedSpeed) {
    throw const HwException(
      'The fan controller still reports a held level after the firmware\'s '
      'curve was sent',
    );
  }
  return after;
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

/// [applyPowerProfile] for a preset that was chosen in an earlier run: only
/// when the firmware still lists it with the same figures.
CoolingState putPowerBack(RawHw hw, PowerChoice choice) {
  if (!choice.listedBy(readCooling(hw, null))) {
    throw HwException(
      'The firmware no longer lists ${choice.label} with the figures it had '
      'when you chose it, so nothing was changed',
    );
  }
  return applyPowerProfile(hw, choice.name);
}
