@TestOn('windows')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:ember/hw/leds.dart';
import 'package:ember/hw/raw.dart';
import 'package:ember/hw/sim.dart';
import 'package:flutter_test/flutter_test.dart';

/// Holds the pretend NUC's lights to the firmware of a real NUC 11:
///
///   $env:EMBER_ACPI = 'C:\a\folder'   # with acpiexec.exe and dsdt.aml
///   flutter test test/firmware_test.dart
///
/// `dsdt.aml` is the NUC's own table, from the registry (docs/building.md);
/// it is Intel's, and not in this repository. ACPICA's `acpiexec` runs the
/// code in it, in some minutes. That is an ordinary program with registers of
/// its own making, so nothing here reaches any hardware.
void main() {
  final folder = Platform.environment['EMBER_ACPI'];
  final skip = folder == null ? 'EMBER_ACPI is not set' : null;

  test(
    'the pretend NUC answers for its lights as the firmware does',
    () async {
      final sim = SimHw();
      final link = findLedMethods(sim.wmiMethods());
      final calls = _calls();
      final theirs = await _firmware(folder!, calls);
      final differences = <String>[];
      for (final (i, (method, command)) in calls.indexed) {
        final ours = hex(sim.wmiCall(link[method]!, command));
        if (ours != theirs[i]) {
          differences.add(
            'call $i, method $method (${hex(command)}): '
            'firmware ${theirs[i]}, pretend NUC $ours',
          );
        }
      }
      expect(
        differences.take(20),
        isEmpty,
        reason: '${differences.length} of ${calls.length} answers differ',
      );
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 20)),
  );
}

typedef _Call = (int method, List<int> command);

/// Every light given a look of its own for all it can show, then every
/// question there is, then changes and questions in no order, sensible or
/// not, and all the settings once more.
List<_Call> _calls() {
  const lights = [0, 2, 4, 5, 6], choices = [0, 1, 2, 4, 5];
  final calls = <_Call>[];
  var value = 0;
  for (final light in lights) {
    for (final choice in choices) {
      calls.add((LedMethod.setIndicator, [light, choice, 0, 0]));
      for (final item in itemsFor(choice, ColorKind.rgb)) {
        value = (value + 1) % 251;
        final set = item.kind.isChoice ? value % 2 : value;
        calls.add((LedMethod.setItem, [light, choice, item.index, set]));
      }
    }
  }
  void askAll({required bool sensible}) {
    for (var light = 0; light < 8; light++) {
      final there = lights.contains(light);
      if (!there && sensible) continue;
      calls.add((LedMethod.query, [1, light, 0, 0]));
      calls.add((LedMethod.query, [2, light, 0, 0]));
      calls.add((LedMethod.get, [0, light, 0, 0]));
      for (var choice = 0; choice < 8; choice++) {
        final real = there && choices.contains(choice);
        if (!real && sensible) continue;
        calls.add((LedMethod.query, [3, light, choice, 0]));
        for (var item = 0; item < (real ? 19 : 1); item++) {
          calls.add((LedMethod.get, [1, light, choice, item]));
        }
      }
    }
  }

  askAll(sensible: false);
  for (final question in const [0, 4]) {
    calls.add((LedMethod.query, [question, 0, 0, 0]));
  }
  calls.add((LedMethod.get, [2, 0, 0, 0]));
  calls.add((LedMethod.version, [1, 0, 0, 0]));
  final random = Random(11);
  int below(int n) => random.nextInt(n);
  for (var i = 0; i < 500; i++) {
    final value = random.nextBool() ? below(10) : below(256);
    calls.add(switch (below(12)) {
      0 => (LedMethod.save, [below(3), 0, 0, 0]),
      1 => (8, [below(3), below(8), 0, 0]),
      2 || 3 => (LedMethod.setIndicator, [below(8), below(8), value, value]),
      4 || 5 => (LedMethod.get, [below(3), below(8), below(8), below(20)]),
      _ => (LedMethod.setItem, [below(8), below(8), below(20), value]),
    });
  }
  askAll(sensible: true);
  return calls;
}

/// What the firmware answers to [calls], one after the other.
Future<List<String>> _firmware(String folder, List<_Call> calls) async {
  final process = await Process.start('$folder\\acpiexec.exe', [
    '-di',
    '-fv',
    '0x0',
    '$folder\\dsdt.aml',
  ]);
  final said = process.stdout.transform(latin1.decoder).join();
  final complaints = process.stderr.drain<void>();
  for (final (method, command) in calls) {
    process.stdin.writeln(
      'evaluate \\AMW0.WMAA 0 ${method.toRadixString(16)} (${hex(command)})',
    );
  }
  process.stdin.writeln('quit');
  await process.stdin.close();
  final answers = [
    for (final match in RegExp(
      r'^\s+0000: ((?:[0-9A-F]{2} ){4})',
      multiLine: true,
    ).allMatches(await said))
      match[1]!.trim().toLowerCase(),
  ];
  await complaints;
  if (answers.length != calls.length) {
    fail('${calls.length} calls, ${answers.length} answers');
  }
  return answers;
}
