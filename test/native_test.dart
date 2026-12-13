@TestOn('windows')
library;

import 'dart:ffi';
import 'dart:io';

import 'package:ember/hw/cooling.dart';
import 'package:ember/hw/leds.dart';
import 'package:ember/hw/monitor.dart';
import 'package:ember/hw/native.dart';
import 'package:ember/hw/raw.dart';
import 'package:ember/hw/report.dart';
import 'package:ember/screen/link.dart';
import 'package:ember/screen/native_link.dart';
import 'package:ffi/ffi.dart';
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

  test('Windows lists its serial ports and USB screens, opening none', () {
    // On the build machine there is no screen: the lists are simply
    // empty of them, and nothing is opened or written to.
    final ports = NativeScreenBus().ports();
    for (final port in ports) {
      expect(port.id, isNotEmpty);
      // ignore: avoid_print
      print(
        '${port.id}: ${port.kind?.label ?? 'not a screen Ember draws for'}',
      );
    }
    expect(ports.where((p) => p.kind == ScreenKind.large), isEmpty);
  }, skip: skip);

  test('only a plugged-in screen is ever opened, by either road', () {
    final library = DynamicLibrary.open(dll!);
    final usb = library
        .lookupFunction<
          Int32 Function(Pointer<Utf8>, Pointer<Int32>, Pointer<Uint32>),
          int Function(Pointer<Utf8>, Pointer<Int32>, Pointer<Uint32>)
        >('ember_usb_open');
    final serial = library
        .lookupFunction<
          Int32 Function(Pointer<Utf8>, Int32, Pointer<Int32>, Pointer<Uint32>),
          int Function(Pointer<Utf8>, int, Pointer<Int32>, Pointer<Uint32>)
        >('ember_serial_open');
    using((arena) {
      final handle = arena<Int32>();
      final detail = arena<Uint32>();
      // Another product of the same maker, a mouse receiver, and the right
      // screen that is not plugged in.
      for (final id in [
        r'USB\VID_1CBE&PID_0088\1',
        r'USB\VID_046D&PID_C52B\1',
        r'USB\VID_1CBE&PID_0050\NOT-PLUGGED-IN',
        '',
      ]) {
        final result = usb(id.toNativeUtf8(allocator: arena), handle, detail);
        expect(result, lessThan(0), reason: id);
        expect(handle.value, 0, reason: id);
      }
      // A port that is not a screen, a port that does not exist, a file.
      for (final name in ['COM1', 'COM250', r'C:\Windows\win.ini', '']) {
        final result = serial(
          name.toNativeUtf8(allocator: arena),
          1,
          handle,
          detail,
        );
        expect(result, lessThan(0), reason: name);
        expect(handle.value, 0, reason: name);
      }
    });
    // Through Ember's own code the answer is a sentence, not a number.
    expect(
      () => NativeScreenBus().open(
        const ScreenPort(
          'USB',
          id: r'USB\VID_1CBE&PID_0050\NOT-PLUGGED-IN',
          path: r'\\?\nothing',
        ),
      ),
      throwsA(isA<LinkException>()),
    );
  }, skip: skip);

  test('who is signed in, and whether the screen starts at sign-in', () {
    final session = NativeHw().session();
    expect(session, isA<Map>());
    // ignore: avoid_print
    print('session: $session');
    // Asking changes nothing; on the build machine it was never switched on.
    expect(nativeScreenStartup(0), isFalse);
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
