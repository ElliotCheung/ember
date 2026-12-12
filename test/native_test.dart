@TestOn('windows')
library;

import 'dart:io';

import 'package:ember/hw/cooling.dart';
import 'package:ember/hw/leds.dart';
import 'package:ember/hw/monitor.dart';
import 'package:ember/hw/native.dart';
import 'package:ember/hw/raw.dart';
import 'package:ember/hw/report.dart';
import 'package:flutter_test/flutter_test.dart';

/// Runs the built `ember_hw.dll` on whatever Windows computer this is:
///
///   $env:EMBER_HW_DLL = 'build\windows\x64\runner\Release\ember_hw.dll'
///   flutter test test/native_test.dart
///
/// Everything here only reads. On a computer that is not a NUC the firmware
/// and the driver are simply absent, and the point is that Ember says so in
/// plain words instead of failing.
void main() {
  final dll = Platform.environment['EMBER_HW_DLL'];
  final skip = dll == null ? 'EMBER_HW_DLL is not set' : null;
  NativeHw.libraryPath = dll;

  test('Windows answers who and what this computer is', () {
    final hw = NativeHw();
    final info = hw.systemInfo();
    expect(info['windows'], isNotEmpty);
    expect(info['processor'], isNotEmpty);
    final first = hw.sample();
    expect(first['memoryTotal'], greaterThan(0));
    expect(first['drives'], isNotEmpty);
    sleep(const Duration(milliseconds: 600));
    final reading = readMonitor(hw, EcKind.unknown);
    expect(reading.cpuLoad, inInclusiveRange(0, 100));
    expect(reading.memoryUsed, inExclusiveRange(0, 1));
    expect(reading.uptimeSeconds, greaterThan(0));
  }, skip: skip);

  test('the driver is only ever sent requests on the list', () {
    final hw = NativeHw();
    // Set fan duty, which Ember never sends, and a made-up code.
    for (final code in [0x9C40A040, 0x9C40A04C, 0x9C40600C, 0x12345678]) {
      expect(
        () => hw.driverIo(code, List.filled(8, 0)),
        throwsA(
          isA<HwException>().having(
            (e) => e.message,
            'message',
            contains('not a request Ember sends'),
          ),
        ),
      );
    }
    // A listed code with the wrong size is refused the same way.
    expect(
      () => hw.driverIo(Ioctl.writePowerLimit, [1, 2, 3]),
      throwsA(isA<HwException>()),
    );
  }, skip: skip);

  test('a computer without the NUC firmware reads as one, calmly', () {
    final hw = NativeHw();
    final cooling = readCooling(hw, null);
    final leds = readLeds(hw, null);
    if (hw.driverPresent) {
      // A real NUC: nothing more to assert here, the report below says it.
      expect(cooling.ec, isNot(EcKind.unknown));
    } else {
      expect(cooling.fanBlock, isNotNull);
      expect(cooling.powerBlock, isNotNull);
      expect(cooling.fans, isEmpty);
    }
    expect(leds.zones.isEmpty, leds.problem != null);
  }, skip: skip);

  test('the hardware report is made and printed', () {
    final report = buildReport(NativeHw(), 'test');
    expect(report, contains('== Computer =='));
    expect(report, contains('== Windows sensors =='));
    // Printed so a run on a real NUC shows what its firmware answers.
    // ignore: avoid_print
    print(report);
  }, skip: skip);
}
