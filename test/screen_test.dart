import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:ember/app_settings.dart';
import 'package:ember/hw/monitor.dart';
import 'package:ember/hw/raw.dart';
import 'package:ember/hw/sim.dart';
import 'package:ember/screen/des.dart';
import 'package:ember/screen/link.dart';
import 'package:ember/screen/output.dart';
import 'package:ember/screen/png.dart';
import 'package:ember/screen/runner.dart';
import 'package:ember/screen/sim_screen.dart';
import 'package:ember/screen/turing.dart';
import 'package:ember/screen/turing_usb.dart';
import 'package:ember/ui/screen_panel.dart';
import 'package:fluent_ui/fluent_ui.dart' show ThemeMode;
import 'package:flutter_test/flutter_test.dart';

Uint8List picture(int Function(int x, int y) colour) {
  final out = Uint8List(panelWidth * panelHeight * 4);
  for (var y = 0; y < panelHeight; y++) {
    for (var x = 0; x < panelWidth; x++) {
      final c = colour(x, y), at = (y * panelWidth + x) * 4;
      out[at] = (c >> 16) & 0xff;
      out[at + 1] = (c >> 8) & 0xff;
      out[at + 2] = c & 0xff;
      out[at + 3] = 255;
    }
  }
  return out;
}

void main() {
  test('a request packs four ten-bit numbers and its number', () {
    expect(request(197, 0, 0, 479, 319), [0, 0, 7, 125, 63, 197]);
    expect(request(110, 102), [25, 128, 0, 0, 0, 110]);
    expect(request(109), [0, 0, 0, 0, 0, 109]);
  });

  test('colours are packed five, six and five bits', () {
    final pixels = to565(
      Uint8List.fromList([255, 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 255]),
    );
    expect(pixels, [0xf800, 0x07e0, 0x001f]);
  });

  test('only a screen of the right kind is written to', () {
    expect(
      const ScreenPort(
        'COM3',
        id: r'USB\VID_1A86&PID_5722\5&1234&0&2',
      ).isScreen,
      isTrue,
    );
    expect(
      const ScreenPort(
        'COM4',
        id: r'USB\VID_0483&PID_5740\USB35INCHIPSV2',
      ).isScreen,
      isTrue,
    );
    expect(
      const ScreenPort('COM5', id: r'USB\VID_2341&PID_0043\85735313').isScreen,
      isFalse,
    );
    expect(const ScreenPort('COM1', id: r'ACPI\PNP0501\0').isScreen, isFalse);
  });

  test('the pretend screen ends up showing the picture that was sent', () {
    final sim = SimScreen();
    final feed = ScreenFeed(sim);
    final sent = picture((x, y) => (x * 255 ~/ 479) << 16 | (y * 255 ~/ 319));
    final status = feed.show(sent, brightness: 40);
    expect(status.state, ScreenState.showing);
    expect(status.port, 'COM7');
    expect(status.model, 'USB Monitor 3.5');
    expect(sim.width, panelWidth);
    expect(sim.height, panelHeight);
    expect(sim.orientation, 2);
    expect(sim.brightness, 40);
    expect(sim.lit, isTrue);
    expect(sim.glass, to565(sent));
    expect(sim.log.first, 'hello');
  });

  test('a second picture sends only what changed', () {
    final sim = SimScreen();
    final feed = ScreenFeed(sim);
    final first = picture((x, y) => 0x202020);
    final whole = feed.show(first).sent;
    expect(whole, greaterThan(panelWidth * panelHeight * 2));

    // A small square changes, across the corner of four tiles.
    final second = picture(
      (x, y) => x >= 95 && x < 105 && y >= 55 && y < 65 ? 0xc96a4b : 0x202020,
    );
    final before = sim.received;
    final status = feed.show(second);
    expect(status.sent, 6 + 40 * 40 * 2);
    expect(sim.received - before, status.sent);
    expect(sim.glass, to565(second));

    // Nothing changes: nothing is sent.
    expect(feed.show(second).sent, 0);
  });

  test('changed squares that touch are joined', () {
    final a = Uint16List(panelWidth * panelHeight);
    final b = Uint16List.fromList(a);
    for (var y = 100; y < 200; y++) {
      b[y * panelWidth + 10] = 1; // a tall thin line
    }
    b[310 * panelWidth + 470] = 1; // and a dot far away
    expect(changed(a, b), [
      (x: 0, y: 100, width: 20, height: 100),
      (x: 460, y: 300, width: 20, height: 20),
    ]);
    expect(changed(null, b).single.width, panelWidth);
  });

  test('the first model, which stays silent at hello, is taken too', () {
    final sim = SimScreen(answersHello: false);
    final status = ScreenFeed(sim).show(picture((x, y) => 0xffffff));
    expect(status.state, ScreenState.showing);
    expect(status.model, 'Turing 3.5');
  });

  test('flipping turns the picture round and sends it whole again', () {
    final sim = SimScreen();
    final feed = ScreenFeed(sim);
    final image = picture((x, y) => x < 240 ? 0xff0000 : 0x0000ff);
    feed.show(image);
    final status = feed.show(image, flipped: true);
    expect(sim.orientation, 3);
    expect(status.sent, greaterThan(panelWidth * panelHeight * 2));
    expect(sim.glass, to565(image));
  });

  test('with no screen plugged in, Ember keeps looking and writes nowhere', () {
    final sim = SimScreen(attached: false);
    final feed = ScreenFeed(sim);
    final image = picture((x, y) => 0);
    expect(feed.show(image).state, ScreenState.looking);
    expect(sim.opens, 0);
    expect(sim.received, 0);
    // Plugged in later: found at the next look.
    sim.attached = true;
    final states = [for (var i = 0; i < 4; i++) feed.show(image).state];
    expect(states.last, ScreenState.showing);
    expect(sim.opens, 1);
  });

  test('a pulled cable is a problem, then the picture comes back whole', () {
    final sim = SimScreen();
    final feed = ScreenFeed(sim);
    final image = picture((x, y) => 0x336699);
    feed.show(image);
    sim.attached = false;
    final gone = feed.show(picture((x, y) => 0x996633));
    expect(gone.state, ScreenState.problem);
    expect(gone.problem, contains('stopped answering'));
    sim.attached = true;
    sim.glass = Uint16List(panelWidth * panelHeight);
    ScreenStatus? back;
    for (var i = 0; i < 4; i++) {
      back = feed.show(image);
    }
    expect(back!.state, ScreenState.showing);
    expect(sim.glass, to565(image));
    expect(sim.opens, 2);
  });

  test('a screen that will not talk with flow control is tried without', () {
    final sim = SimScreen(deafToFlow: true);
    final feed = ScreenFeed(sim);
    final image = picture((x, y) => 0x123456);
    expect(feed.show(image).state, ScreenState.problem);
    ScreenStatus? next;
    for (var i = 0; i < 4; i++) {
      next = feed.show(image);
    }
    expect(next!.state, ScreenState.showing);
    expect(sim.glass, to565(image));
  });

  test('closing turns the screen dark', () {
    final sim = SimScreen();
    final feed = ScreenFeed(sim)..show(picture((x, y) => 0xffffff));
    feed.close();
    expect(sim.lit, isFalse);
    expect(sim.rgba().every((b) => b == 0 || b == 255), isTrue);
    expect(sim.log.last, 'off');
  });

  test('the larger models are refused in plain words', () {
    final sim = _BigScreen();
    final status = ScreenFeed(sim).show(picture((x, y) => 0));
    expect(status.state, ScreenState.problem);
    expect(status.problem, contains('5-inch'));
    expect(sim.drawn, isFalse);
  });

  test('a status survives being written down and read back', () {
    const status = ScreenStatus(
      ScreenState.showing,
      port: 'COM7',
      model: 'Turing 3.5',
      sent: 12,
    );
    final back = ScreenStatus.fromJson(status.toJson());
    expect(back.state, ScreenState.showing);
    expect(back.port, 'COM7');
    expect(back.model, 'Turing 3.5');
    expect(back.problem, isNull);
    expect(back.sent, 12);
  });

  group('the screen program', () {
    late Directory folder;
    setUp(() => folder = Directory.systemTemp.createTempSync('ember-screen'));
    tearDown(() => folder.deleteSync(recursive: true));

    testWidgets('draws the readings onto the screen and says how it went', (
      tester,
    ) async {
      final sim = SimScreen();
      final hw = SimHw();
      final status = '${folder.path}/screen-status.json';
      var settings = AppSettings.memory(screenOn: true);
      final runner = ScreenRunner(
        backend: SimBackend(hw),
        output: InlineOutput(sim),
        settings: () => settings,
        host: 'PHANTOM',
        statusPath: status,
        systemDark: () => false,
        addresses: () async => const [
          (name: 'Tailscale', address: '100.101.4.7'),
        ],
        clock: () => DateTime(2026, 12, 13, 7, 41),
      );
      await tester.runAsync(() async {
        expect(await runner.tick(), isTrue);
        expect(runner.last!.state, ScreenState.showing);
        expect(sim.width, panelWidth);
        // The page colour in the corner, and more than one colour in all.
        expect(
          sim.glass.first,
          to565(Uint8List.fromList([250, 248, 243, 255])).single,
        );
        expect(sim.glass.toSet().length, greaterThan(20));
        expect(runner.shown!.presence, 'Remote Desktop from STUDY-LAPTOP');
        expect(runner.shown!.addresses.single.address, '100.101.4.7');
        expect((await readScreenStatus(status))!.port, 'COM7');
        // It only reads.
        expect(hw.log, isEmpty);

        // A second picture a moment later sends far less than a whole one.
        final before = sim.received;
        expect(await runner.tick(), isTrue);
        expect(sim.received - before, lessThan(panelWidth * panelHeight));

        // A dark theme in the settings turns the picture dark.
        settings = AppSettings.memory(theme: ThemeMode.dark, screenOn: true);
        await runner.tick();
        expect(
          sim.glass.first,
          to565(Uint8List.fromList([28, 27, 25, 255])).single,
        );

        // Switched off in the window: the screen goes dark and it ends.
        settings = AppSettings.memory();
        expect(await runner.tick(), isFalse);
        expect(sim.lit, isFalse);
        expect(File(status).existsSync(), isFalse);
      });
    });

    testWidgets('with no screen it only looks: nothing is read or drawn, and '
        'the status is written no faster than the window needs', (
      tester,
    ) async {
      final sim = SimScreen(attached: false);
      final backend = _CountingBackend();
      final status = '${folder.path}/screen-status.json';
      var asked = 0;
      final runner = ScreenRunner(
        backend: backend,
        output: InlineOutput(sim),
        settings: () => AppSettings.memory(screenOn: true),
        host: 'PHANTOM',
        statusPath: status,
        systemDark: () => false,
        addresses: () async {
          asked++;
          return const [];
        },
      );
      await tester.runAsync(() async {
        expect(await runner.tick(), isTrue);
        expect((await readScreenStatus(status))!.state, ScreenState.looking);
        final first = File(status).readAsStringSync();
        for (var i = 0; i < 5; i++) {
          expect(await runner.tick(), isTrue);
        }
        expect(File(status).readAsStringSync(), first, reason: 'no news');
        expect(backend.calls, 0);
        expect(asked, 0);
        expect(runner.shown, isNull);
        expect(runner.pace, const Duration(seconds: 10));
        // A look has to fall well inside the time after which the window
        // takes the program for gone.
        expect(runner.pace, lessThan(const Duration(seconds: 15)));

        // Plugged in: the next look draws at once, and says so at once.
        sim.attached = true;
        await runner.tick();
        expect(runner.last!.state, ScreenState.showing);
        expect((await readScreenStatus(status))!.state, ScreenState.showing);
        expect(runner.pace, const Duration(seconds: 2));

        // A new picture is not news; only that it is still showing is.
        final showing = File(status).readAsStringSync();
        await runner.tick();
        expect(File(status).readAsStringSync(), showing);

        // Pulled out: said at once, and looked for again soon.
        sim.attached = false;
        for (
          var i = 0;
          i < 5 && runner.last!.state == ScreenState.showing;
          i++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
          await runner.tick();
        }
        expect(runner.last!.state, ScreenState.problem);
        expect((await readScreenStatus(status))!.state, ScreenState.problem);
        expect(runner.pace, const Duration(seconds: 6));
        final calls = backend.calls;
        await runner.tick();
        expect(runner.last!.state, ScreenState.looking);
        expect(backend.calls, calls);

        // Asked to close: no word is left behind, and none follows.
        runner.leave();
        await runner.tick();
        expect(File(status).existsSync(), isFalse);
      });
    });

    test('looking from the second isolate answers, helper or not', () async {
      // Here there is no helper to load: a problem in words, not a wait.
      final output = IsolateOutput();
      final found = await output.look().timeout(const Duration(seconds: 20));
      expect(found.state, ScreenState.problem);
      expect(found.width, isNull);
      await output.close();
      expect((await output.look()).state, ScreenState.looking);
    });

    test('an old status means the program is not running', () async {
      final path = '${folder.path}/screen-status.json';
      File(path).writeAsStringSync(
        jsonEncode({
          ...const ScreenStatus(ScreenState.looking).toJson(),
          'at': DateTime(2026, 12, 13, 7, 0).toIso8601String(),
        }),
      );
      final soon = DateTime(2026, 12, 13, 7, 0, 5);
      final gone = DateTime(2026, 12, 13, 7, 5);
      final status = await readScreenStatus(path, now: soon);
      expect(status!.state, ScreenState.looking);
      expect(await readScreenStatus(path, now: gone), isNull);
      expect(await readScreenStatus('${folder.path}/missing.json'), isNull);
    });

    test('each program saves only what it changed', () {
      final path = '${folder.path}/settings.json';
      final window = AppSettings.at(path);
      final widget = AppSettings.at(path);
      window
        ..screenOn = true
        ..screenBrightness = 35;
      widget.widgetAt = (40, 60);
      final seen = AppSettings.at(path);
      expect(seen.screenOn, isTrue);
      expect(seen.screenBrightness, 35);
      expect(seen.widgetAt, (40, 60));
      // The widget, which never touched the screen, moves again.
      widget.widgetAt = (41, 61);
      expect(AppSettings.at(path).screenOn, isTrue);
      window.screenBrightness = 500;
      expect(AppSettings.at(path).screenBrightness, 100);
    });
  });

  group('the 5.2-inch screen', () {
    Uint8List large(int Function(int x, int y) colour) {
      const w = 1280, h = 720;
      final out = Uint8List(w * h * 4);
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          final c = colour(x, y), at = (y * w + x) * 4;
          out[at] = c >> 16;
          out[at + 1] = (c >> 8) & 0xff;
          out[at + 2] = c & 0xff;
          out[at + 3] = 255;
        }
      }
      return out;
    }

    test('the cipher gives the published answer and undoes itself', () {
      List<int> hex(String text) => [
        for (var i = 0; i < text.length; i += 2)
          int.parse(text.substring(i, i + 2), radix: 16),
      ];
      // The worked example every description of DES uses.
      expect(
        Des(
          hex('133457799bbcdff1'),
        ).encryptCbc(hex('0123456789abcdef'), List.filled(8, 0)),
        hex('85e813540f0ab405'),
      );
      // Chained, with the screens' key, as openssl gives it.
      final key = 'slv3tuzx'.codeUnits;
      final data = List.generate(500, (i) => (i * 7 + 3) & 0xff);
      final scrambled = Des(key).encryptCbc(data, key);
      expect(scrambled.length, 504);
      expect(scrambled.sublist(0, 16), hex('b877711e210b0deb2ae132930329a678'));
      expect(Des(key).decryptCbc(scrambled, key).sublist(0, 500), data);
    });

    test('a request is 512 bytes that read back as what was asked', () {
      final block = usbRequest(
        UsbRequest.brightness,
        numbers: [61],
        now: DateTime(2026, 12, 13, 0, 0, 2, 500),
      );
      expect(block.length, 512);
      expect(block.sublist(510), [161, 26]);
      expect(block.sublist(504, 510), List.filled(6, 0));
      final head = readUsbRequest(block)!;
      expect(head.sublist(0, 4), [14, 0, 0x1a, 0x6d]);
      // Two and a half seconds past midnight, low byte first.
      expect(ByteData.sublistView(head).getUint32(4, Endian.little), 2500);
      expect(head[8], 61);
      expect(readUsbRequest(Uint8List(512)), isNull);
    });

    test('a PNG goes out and comes back the same', () {
      final rgba = Uint8List.fromList([
        for (var i = 0; i < 5 * 3 * 4; i++) (i * 37) & 0xff,
      ]);
      final png = encodePng(rgba, 5, 3);
      expect(png.sublist(0, 8), [0x89, 0x50, 0x4e, 0x47, 13, 10, 26, 10]);
      final back = decodePng(png);
      expect((back.width, back.height), (5, 3));
      expect(back.rgba, rgba);
      png[40] ^= 1;
      expect(() => decodePng(png), throwsFormatException);
    });

    test('a quarter turn and back', () {
      // Two across, one down: red then green.
      final row = Uint8List.fromList([255, 0, 0, 255, 0, 255, 0, 255]);
      final turned = quarterTurn(row, 2, 1, clockwise: true);
      // Now one across, two down, red on top.
      expect(turned, row);
      final other = quarterTurn(row, 2, 1, clockwise: false);
      expect(other, [0, 255, 0, 255, 255, 0, 0, 255]);
      final image = Uint8List.fromList([for (var i = 0; i < 4 * 3 * 4; i++) i]);
      expect(
        quarterTurn(
          quarterTurn(image, 4, 3, clockwise: true),
          3,
          4,
          clockwise: false,
        ),
        image,
      );
    });

    test('is found among other USB devices and shows the whole picture', () {
      final sim = SimScreen(kind: ScreenKind.large);
      final feed = ScreenFeed(sim);
      // A picture drawn for the small screen is not sent: the answer says
      // which size this screen takes.
      final first = feed.show(picture((x, y) => 0x112233));
      expect(first.state, ScreenState.looking);
      expect((first.width, first.height), (1280, 720));
      expect(sim.log, ['sync']);

      final sent = large((x, y) => x < 640 ? 0xfaf8f3 : 0xc96a4b);
      final status = feed.show(sent, width: 1280, height: 720, brightness: 50);
      expect(status.state, ScreenState.showing);
      expect(status.port, 'USB');
      expect(status.model, 'Turing 5.2');
      expect(sim.brightness, 50);
      expect(sim.rgba(), sent);
      // Upright, as the screen itself stands, the left half is on top.
      expect(sim.upright.sublist(0, 3), [0xfa, 0xf8, 0xf3]);
      expect(status.sent, lessThan(1000000));

      // The same picture again is not sent twice.
      final before = sim.received;
      expect(feed.show(sent, width: 1280, height: 720, brightness: 50).sent, 0);
      expect(sim.received, before);

      // Turned round, the other half is on top.
      feed.show(sent, width: 1280, height: 720, brightness: 50, flipped: true);
      expect(sim.upright.sublist(0, 3), [0xc9, 0x6a, 0x4b]);

      // Closing leaves it dark.
      feed.close();
      expect(sim.lit, isFalse);
      expect(sim.upright.sublist(0, 4), [0, 0, 0, 255]);
    });

    test('a picture too busy to fit is sent in coarser colours', () {
      final sim = SimScreen(kind: ScreenKind.large);
      final feed = ScreenFeed(sim);
      // Noise: as badly as a picture can pack.
      final random = Random(7);
      final noise = large((x, y) => random.nextInt(1 << 24));
      final status = feed.show(noise, width: 1280, height: 720);
      // Even coarse noise is over the limit, and that is said, not sent.
      expect(status.state, ScreenState.problem);
      expect(status.problem, contains('too large'));
      expect(sim.log.where((line) => line.startsWith('picture')), isEmpty);
    });

    test('only the 5.2-inch model is taken for a screen', () {
      const path = r'\\?\usb#x';
      expect(
        const ScreenPort(
          'USB',
          id: r'USB\VID_1CBE&PID_0050\A',
          path: path,
        ).kind,
        ScreenKind.large,
      );
      expect(
        const ScreenPort(
          'USB',
          id: r'USB\VID_1CBE&PID_0088\A',
          path: path,
        ).isScreen,
        isFalse,
      );
      // The same numbers on a serial port are not this screen.
      expect(
        const ScreenPort('COM3', id: r'USB\VID_1CBE&PID_0050\A').isScreen,
        isFalse,
      );
    });

    testWidgets('the screen program draws for it at its own size', (
      tester,
    ) async {
      final sim = SimScreen(kind: ScreenKind.large);
      final runner = ScreenRunner(
        backend: SimBackend(SimHw()),
        output: InlineOutput(sim),
        settings: () => AppSettings.memory(screenOn: true),
        host: 'PHANTOM',
        systemDark: () => false,
        addresses: () async => const [],
        clock: () => DateTime(2026, 12, 13, 7, 41),
      );
      await tester.runAsync(() async {
        expect(await runner.tick(), isTrue);
        final status = runner.last!;
        expect(status.state, ScreenState.showing);
        expect((status.width, status.height), (1280, 720));
        final shown = sim.rgba();
        // The page colour in the corner, and a drawing, not a flat field.
        expect(shown.sublist(0, 4), [250, 248, 243, 255]);
        expect(Uint32List.sublistView(shown).toSet().length, greaterThan(50));
        expect(status.sent, lessThan(TuringUsbScreen.limit));
      });
    });
  });

  test('the words on the picture', () {
    expect(addressLabel('Ethernet 2', '100.101.4.7'), 'Tailscale');
    expect(addressLabel('Wi-Fi', '192.168.1.20'), 'Wi-Fi');
    expect(addressLabel('Ethernet', '100.20.4.7'), 'Ethernet');
    expect(uptimeWords(3 * 86400 + 4 * 3600), '3 d 4 h');
    expect(uptimeWords(2 * 3600 + 300), '2 h 5 min');
    expect(uptimeWords(120), '2 min');
    PanelData at(Map<String, dynamic> session) =>
        PanelData(host: 'x', now: DateTime(2026), session: session);
    expect(
      at({'state': 0, 'protocol': 0}).presence,
      'Signed in at this computer',
    );
    expect(
      at({'state': 0, 'protocol': 2, 'client': ''}).presence,
      'Remote Desktop connected',
    );
    expect(
      at({'state': 4, 'protocol': 2, 'client': 'A'}).presence,
      'Signed in, nobody connected',
    );
    expect(at({'state': 4, 'protocol': 2}).remote, isFalse);
  });
}

class _CountingBackend extends SimBackend {
  int calls = 0;
  @override
  Future<T> run<A, T>(
    T Function(RawHw hw, A argument) task,
    A argument, {
    Duration? timeout,
  }) {
    calls++;
    return super.run(task, argument, timeout: timeout);
  }
}

class _BigScreen implements ScreenBus, ScreenLink {
  bool drawn = false;
  @override
  List<ScreenPort> ports() => const [
    ScreenPort('COM9', id: r'USB\VID_1A86&PID_5722\USB35INCHIPSV2'),
  ];
  @override
  ScreenLink open(ScreenPort port, {bool flow = true}) => this;
  @override
  void write(Uint8List bytes) {
    if (bytes.length > 16) drawn = true;
  }

  @override
  Uint8List read(int count, Duration timeout) =>
      Uint8List.fromList(List.filled(6, 2));
  @override
  void clearInput() {}
  @override
  void close() {}
}
