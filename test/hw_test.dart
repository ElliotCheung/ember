import 'dart:typed_data';

import 'package:ember/hw/cooling.dart';
import 'package:ember/hw/leds.dart';
import 'package:ember/hw/monitor.dart';
import 'package:ember/hw/raw.dart';
import 'package:ember/hw/report.dart';
import 'package:ember/hw/sim.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('lights', () {
    test('reads every zone the firmware lists', () {
      final state = readLeds(SimHw(), null);
      expect(state.problem, isNull);
      expect(state.zones.map((z) => z.type), [0, 2, 4, 5, 6]);
      expect(state.version, 0x0126);
      final power = state.zones.first;
      expect(power.name, 'Power button');
      expect(power.color, ColorKind.rgb);
      expect(power.indicator, Indicator.powerState);
      expect(power.choices, [0, 1, 2, 5, 6]);
      expect(power.items, hasLength(18));
      expect(power.rgb, 0x2c7be5);
    });

    test('finds the methods by number, whatever they are called', () {
      final link = findLedMethods(const [
        WmiMethod('Anything', 3),
        WmiMethod('Else', 4),
        WmiMethod('PlatformCapabilityReport', 0x601),
      ]);
      expect(link, {3: 'Anything', 4: 'Else'});
    });

    test('reads the current indicator as a bit or as a number', () {
      expect(decodeIndicator(1, 0x67), 0);
      expect(decodeIndicator(0x20, 0x67), 5);
      expect(decodeIndicator(0x40, 0x67), 6);
      // Not a single supported bit: taken as the plain number.
      expect(decodeIndicator(5, 0x67), 5);
      expect(decodeIndicator(0, 0x67), 0);
      expect(decodeIndicator(3, 0x67), isNull);
      final plain = readLeds(SimHw(plainIndicator: true), null);
      expect(plain.zones.last.indicator, Indicator.powerLimit);
    });

    test('switches an indicator and reads it back', () {
      final hw = SimHw();
      final link = readLeds(hw, null).link;
      final zone = setIndicator(hw, (link, 2, Indicator.off));
      expect(zone.indicator, Indicator.off);
      expect(zone.items, isEmpty);
      expect(hw.log, ['led 2 indicator 6']);
    });

    test('changes a colour and reads it back', () {
      final hw = SimHw();
      final link = readLeds(hw, null).link;
      final zone = setItems(hw, (link, 0, 0, {3: 201, 4: 106, 5: 75}));
      expect(zone.rgb, 0xc96a4b);
      expect(hw.log, hasLength(3));
    });

    test('refuses a value outside the published range before sending', () {
      final hw = SimHw();
      final link = readLeds(hw, null).link;
      expect(
        () => setItems(hw, (link, 0, 0, {0: 101})),
        throwsA(isA<HwException>()),
      );
      expect(
        () => setItems(hw, (link, 0, 0, {40: 1})),
        throwsA(isA<HwException>()),
      );
      expect(hw.log, isEmpty);
    });

    test('turns everything off and saves only when asked', () {
      final hw = SimHw();
      final link = readLeds(hw, null).link;
      final state = allOff(hw, link);
      expect(state.zones.every((z) => z.indicator == Indicator.off), isTrue);
      expect(hw.saved, isFalse);
      saveLeds(hw, link);
      expect(hw.saved, isTrue);
    });

    test('says so when there is no firmware interface', () {
      final state = readLeds(SimHw(hasFirmware: false), null);
      expect(state.zones, isEmpty);
      expect(state.problem, contains('no Intel NUC firmware'));
    });
  });

  group('fans', () {
    test('reads modes, presets, speeds and the running mode', () {
      for (final ec in [EcKind.nuc21, EcKind.nuc22]) {
        final state = readCooling(SimHw(ec: ec), null);
        expect(state.ec, ec);
        expect(state.fanCount, 2);
        expect(state.modes, [0, 1, 2]);
        expect(state.biosMode, 1);
        expect(state.presets.keys, [0, 1, 2]);
        expect(state.activeMode, 1);
        expect(state.fans.map((f) => f.name), [
          'Processor fan',
          'Graphics fan',
        ]);
        expect(state.fanBlock, isNull);
        expect(state.temperatures == null, ec == EcKind.nuc21);
      }
    });

    test('sends the firmware preset unchanged, by the right request', () {
      for (final (ec, code) in [
        (EcKind.nuc21, Ioctl.writeFanTable21),
        (EcKind.nuc22, Ioctl.writeFanTable22),
      ]) {
        final hw = _Recording(SimHw(ec: ec));
        final preset = readCooling(hw, null).presets[2]!;
        final after = setFanMode(hw, 2);
        expect(after.activeMode, 2);
        final writes = hw.writes;
        expect(writes, hasLength(1));
        expect(writes.single.$1, code);
        expect(writes.single.$2, preset);
      }
    });

    test('only reads on a controller it does not write to', () {
      final hw = _Recording(SimHw(ec: EcKind.nuc23));
      final state = readCooling(hw, null);
      expect(state.ec, EcKind.nuc23);
      expect(state.fanBlock, isNotNull);
      expect(() => setFanMode(hw, 0), throwsA(isA<HwException>()));
      expect(hw.writes, isEmpty);
    });

    test('never applies Custom, Fixed or an unknown mode', () {
      final hw = _Recording(SimHw());
      for (final mode in [-1, 3, 4, 5, 7]) {
        expect(() => setFanMode(hw, mode), throwsA(isA<HwException>()));
      }
      expect(hw.writes, isEmpty);
    });

    test('names what is missing without the driver or admin rights', () {
      final noDriver = readCooling(SimHw(driverPresent: false), null);
      expect(noDriver.fanBlock, contains('Performance Driver'));
      expect(noDriver.modes, [0, 1, 2]);
      final notAdmin = readCooling(SimHw(elevated: false), null);
      expect(notAdmin.problems['fans'], contains('administrator'));
      expect(notAdmin.fans, isEmpty);
    });

    test('picks the controller layout as Intel\'s service does', () {
      Uint8List report(int flags) => Uint8List(54)..[1] = flags;
      expect(ecKindOf('PHTGL579.0077', report(0)), EcKind.nuc21);
      expect(ecKindOf('PHTGL579.0077', report(1)), EcKind.nuc22);
      expect(ecKindOf('PHTGL579.0077', report(3)), EcKind.nuc23);
      expect(ecKindOf('PHTGL579.0077', report(6)), EcKind.element);
      expect(ecKindOf('PHTGL579.0077', report(2)), EcKind.unknown);
      expect(ecKindOf('EBTGL357.0065', report(3)), EcKind.nuc21);
      expect(ecKindOf('BCTGL357.0065', report(0)), EcKind.bc);
      expect(ecKindOf('PHTGL579.0077', null), EcKind.unknown);
      expect(ecKindOf('PHTGL579.0077', Uint8List(40)), EcKind.unknown);
    });
  });

  group('power', () {
    test('reads the firmware profiles and the BIOS choice', () {
      final state = readCooling(SimHw(), null);
      expect(state.profiles.map((p) => p.label), [
        'Max performance',
        'Balanced',
        'Low power',
      ]);
      expect(state.profiles[1].biosDefault, isTrue);
      expect(state.profiles[1].pl1, 45);
      expect(state.limit!.pl1, 65);
      expect(state.limit!.pl2, 109);
      expect(state.activeProfile, isNull);
    });

    test('changes only the three fields of the limit', () {
      // Enable and clamp bits on both halves, plus stray high bits.
      const current = 0x0041_8348_00DD_8208;
      const profile = PowerProfile('BALANCED', 45, 64, 28, false);
      final value = powerLimitFor(current, profile);
      final limit = PowerLimit(value);
      expect(limit.pl1, 45);
      expect(limit.pl2, 64);
      expect(limit.tauCode, 110);
      expect(limit.tau, 28);
      const touched = 0x3FFF | 0xFE0000 | 0x3FFF00000000;
      expect(value & ~touched, current & ~touched);
      // The same arithmetic as the service, written out.
      var expected = ((current & ~0x3FFF) | (45 << 3)) & ~0x3FFF00000000;
      expected |= 64 << 35;
      expected = (expected & ~0xFE0000) | (110 << 17);
      expect(value, expected);
    });

    test('falls back to the service\'s burst time for an unlisted one', () {
      const profile = PowerProfile('X', 45, 64, 9, false);
      expect(PowerLimit(powerLimitFor(0, profile)).tauCode, 14);
    });

    test('applies a profile and reads it back', () {
      final hw = _Recording(SimHw());
      final after = applyPowerProfile(hw, 'LOW POWER');
      expect(after.activeProfile!.label, 'Low power');
      expect(after.limit!.pl1, 28);
      expect(after.limit!.pl2, 40);
      expect(after.limit!.tau, 8);
      expect(hw.writes.single.$1, Ioctl.writePowerLimit);
      // The enable bit the pretend processor started with is still set.
      expect(after.limit!.raw & (1 << 15), 1 << 15);
    });

    test('leaves a locked limit alone', () {
      final hw = _Recording(SimHw(powerLocked: true));
      expect(readCooling(hw, null).powerBlock, contains('locked'));
      expect(
        () => applyPowerProfile(hw, 'BALANCED'),
        throwsA(isA<HwException>()),
      );
      expect(hw.writes, isEmpty);
    });

    test('refuses profile numbers that do not look like watts', () {
      final report = Uint8List(4 + 35)
        ..[3] = 1
        ..setAll(4, 'BALANCED'.codeUnits)
        ..[36] = 2
        ..[37] = 1
        ..[38] = 28;
      final profile = powerProfilesOf(report).single;
      expect(profile.pl1, 2);
      final hw = _Recording(_OddProfiles(report));
      expect(
        () => applyPowerProfile(hw, 'BALANCED'),
        throwsA(isA<HwException>()),
      );
      expect(hw.writes, isEmpty);
    });

    test('cleans profile names as the service does', () {
      final report = Uint8List(4 + 70)..[3] = 2;
      report.setAll(4, [0x80, ...'LOW POWER'.codeUnits]);
      report.setAll(4 + 32, [28, 40, 8]);
      report.setAll(39, [1, 2, ...'BALANCED ENABLED'.codeUnits]);
      report.setAll(39 + 32, [45, 64, 28]);
      final profiles = powerProfilesOf(report);
      expect(profiles.map((p) => p.name), ['LOW POWER', 'BALANCED']);
      expect(profiles.first.biosDefault, isTrue);
      expect(powerProfilesOf(Uint8List.fromList([0xE1, 0, 0, 0])), isEmpty);
    });
  });

  test('the monitor reads Windows and the driver together', () {
    final reading = readMonitor(SimHw(ec: EcKind.nuc22), EcKind.nuc22);
    expect(reading.memoryUsed, inInclusiveRange(0.3, 0.6));
    expect(reading.drives, hasLength(2));
    expect(reading.gpus.single.name, contains('RTX'));
    expect(reading.fans, hasLength(2));
    expect(reading.temperatures, isNotNull);
    final plain = readMonitor(SimHw(elevated: false), EcKind.nuc21);
    expect(plain.fans, isEmpty);
    expect(plain.cpuLoad, isNotNull);
  });

  test('the hardware report reads and never writes', () {
    final hw = _Recording(SimHw());
    final report = buildReport(hw, '0.1.0');
    expect(report, contains('PlatformCapabilityReport'));
    expect(report, contains('preset Quiet: 00 01 00 01'));
    expect(report, contains('BALANCED: PL1 45 W'));
    expect(report, contains('Power button: rgb'));
    expect(hw.writes, isEmpty);
    expect((hw.inner as SimHw).log, isEmpty);
    expect(
      buildReport(SimHw(hasFirmware: false, driverPresent: false), '0.1.0'),
      contains('failed'),
    );
  });
}

/// Records every driver request that changes something.
class _Recording implements RawHw {
  final RawHw inner;
  _Recording(this.inner);
  final List<(int, List<int>)> writes = [];

  @override
  bool get elevated => inner.elevated;
  @override
  bool get driverPresent => inner.driverPresent;
  @override
  Map<String, String> systemInfo() => inner.systemInfo();
  @override
  List<WmiMethod> wmiMethods() => inner.wmiMethods();
  @override
  Uint8List wmiCall(String method, List<int> input) =>
      inner.wmiCall(method, input);
  @override
  Map<String, dynamic> sample() => inner.sample();
  @override
  Uint8List driverIo(int code, [List<int> input = const []]) {
    if (input.length > 1) writes.add((code, List.of(input)));
    return inner.driverIo(code, input);
  }
}

/// A pretend NUC whose firmware lists other power profiles.
class _OddProfiles extends SimHw {
  final Uint8List report;
  _OddProfiles(this.report);
  @override
  Uint8List wmiCall(String method, List<int> input) =>
      (method == Wmi.profileReport || method == Wmi.accessV1) && input[0] == 1
      ? report
      : super.wmiCall(method, input);
}
