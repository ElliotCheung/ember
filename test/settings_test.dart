// The settings file is shared by the window, the desktop widget and the USB
// screen's program. These check that none of them ever reads half a file,
// loses another's change, or takes an unreadable file for "everything off".
import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:ember/app_settings.dart';
import 'package:ember/hw/sim.dart';
import 'package:ember/screen/output.dart';
import 'package:ember/screen/runner.dart';
import 'package:ember/screen/sim_screen.dart';
import 'package:fluent_ui/fluent_ui.dart' show ThemeMode;
import 'package:flutter_test/flutter_test.dart';

/// Another program changing its own settings as fast as it can.
void _otherProgram((String, int) job) {
  final (path, times) = job;
  final settings = AppSettings.at(path);
  for (var i = 0; i < times; i++) {
    settings.widgetAt = (i, i * 2);
    settings.screenFlipped = i.isEven;
  }
}

void main() {
  late Directory folder;
  late String path;
  setUp(() {
    folder = Directory.systemTemp.createTempSync('ember-settings');
    path = '${folder.path}\\settings.json';
  });
  tearDown(() {
    try {
      folder.deleteSync(recursive: true);
    } on FileSystemException {
      // Windows may still hold the folder for a moment.
    }
  });

  test('a file that cannot be read keeps the last good settings', () {
    AppSettings.at(path)
      ..screenOn = true
      ..screenBrightness = 80
      ..theme = ThemeMode.dark;
    final program = AppSettings.at(path);
    expect(program.readOk, isTrue);
    expect(program.screenOn, isTrue);

    // Half a file, as a write cut short would leave it.
    File(path).writeAsStringSync('{"theme":"dark","screenOn":tr');
    expect(program.reload(), isFalse);
    expect(program.readOk, isFalse);
    expect(program.screenOn, isTrue);
    expect(program.screenBrightness, 80);
    expect(program.theme, ThemeMode.dark);

    // A change saved now is put over what was last read, not over nothing.
    program.screenFlipped = true;
    final after = AppSettings.at(path);
    expect(after.readOk, isTrue);
    expect(after.screenOn, isTrue);
    expect(after.screenBrightness, 80);
    expect(after.theme, ThemeMode.dark);
    expect(after.screenFlipped, isTrue);
    expect(program.reload(), isTrue);
  });

  test('a file unreadable from the start is not taken for "off"', () {
    File(path).writeAsStringSync('not json at all');
    final settings = AppSettings.at(path);
    expect(settings.readOk, isFalse);
    expect(settings.screenOn, isFalse, reason: 'the default, but not known');

    // No file at all is a plain first start: the defaults are the truth.
    final fresh = AppSettings.at('${folder.path}\\none.json');
    expect(fresh.readOk, isTrue);
    expect(fresh.screenOn, isFalse);
  });

  test('reload follows what another program wrote, and says when it '
      'changed', () {
    final window = AppSettings.at(path)..screenOn = true;
    final program = AppSettings.at(path);
    var told = 0;
    program.addListener(() => told++);
    expect(program.reload(), isTrue);
    expect(told, 0);
    window.screenBrightness = 30;
    expect(program.reload(), isTrue);
    expect(program.screenBrightness, 30);
    expect(told, 1);
  });

  test('the screen program does not go dark over an unreadable file', () async {
    AppSettings.at(path).screenOn = true;
    final kept = AppSettings.at(path);
    final screen = SimScreen();
    final runner = ScreenRunner(
      backend: SimBackend(),
      output: InlineOutput(screen),
      settings: () => kept..reload(),
      host: 'nuc',
      systemDark: () => false,
      addresses: () async => const [],
    );
    expect(await runner.tick(), isTrue);

    File(path).writeAsStringSync('{"screenOn":');
    expect(await runner.tick(), isTrue, reason: 'unreadable is not off');
    File(path).writeAsStringSync('');
    expect(await runner.tick(), isTrue);

    // Read whole and saying off: now it ends.
    AppSettings.at(path).screenOn = false;
    expect(await runner.tick(), isTrue, reason: 'still on in what was read');
    File(path).writeAsStringSync('{"screenOn":false}');
    expect(await runner.tick(), isFalse);
  });

  test('a whole write leaves nothing beside the file', () {
    writeFileWhole(path, '{"a":1}');
    writeFileWhole(path, '{"a":2}');
    expect(File(path).readAsStringSync(), '{"a":2}');
    expect(folder.listSync().map((f) => f.uri.pathSegments.last), [
      'settings.json',
    ]);
  });

  // Six hundred writes, each down to the disk: 14 seconds on a machine of
  // GitHub's with a good day, more than the usual 30 on one with a bad one.
  test('two programs writing at once: no half file is ever read and no '
      'change is lost', () async {
    final window = AppSettings.at(path)
      ..screenOn = true
      ..theme = ThemeMode.dark;
    const times = 300;
    final other = Isolate.run(() => _otherProgram((path, times)));

    var reads = 0, unreadable = 0, wrong = 0;
    var done = false;
    unawaited(other.whenComplete(() => done = true));
    var brightness = 10;
    while (!done) {
      // The window keeps changing its own setting...
      brightness = brightness >= 100 ? 10 : brightness + 1;
      window.screenBrightness = brightness;
      // ...and a third program reads the file from scratch.
      final seen = AppSettings.at(path);
      reads++;
      if (!seen.readOk) {
        unreadable++;
      } else if (!seen.screenOn || seen.theme != ThemeMode.dark) {
        // Read whole, but without what was there before the race began.
        wrong++;
      }
      await Future<void>.delayed(Duration.zero);
    }
    await other;
    // Let a write that was refused have its later tries.
    for (var i = 0; i < 100 && window.unsaved; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }

    expect(reads, greaterThan(20));
    expect(wrong, 0, reason: 'a whole read never lacks the earlier settings');
    expect(unreadable, 0, reason: 'the file is never seen half written');
    final end = AppSettings.at(path);
    expect(end.readOk, isTrue);
    expect(end.screenOn, isTrue);
    expect(end.theme, ThemeMode.dark);
    expect(end.screenBrightness, brightness, reason: "the window's change");
    expect(end.widgetAt, (times - 1, (times - 1) * 2), reason: "the other's");
    expect(end.screenFlipped, (times - 1).isEven);
  }, timeout: const Timeout(Duration(minutes: 2)));
}
