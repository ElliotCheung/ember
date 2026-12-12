import 'package:ember/app.dart';
import 'package:ember/app_settings.dart';
import 'package:ember/hw/cooling.dart';
import 'package:ember/hw/leds.dart';
import 'package:ember/hw/sim.dart';
import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter_test/flutter_test.dart';

/// Starts the whole app against a pretend NUC, in a window of [size].
Future<SimHw> start(
  WidgetTester tester, {
  SimHw? hw,
  Size size = const Size(1280, 900),
  String? startupProblem,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final sim = hw ?? SimHw();
  await tester.pumpWidget(
    EmberApp(
      settings: AppSettings.memory(),
      backend: SimBackend(sim),
      startupProblem: startupProblem,
    ),
  );
  await tester.pumpAndSettle();
  return sim;
}

/// Lets toasts run out and takes the app down, so no timer outlives a test.
Future<void> finish(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 13));
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
}

Future<void> go(WidgetTester tester, String page) async {
  await tester.tap(find.byKey(ValueKey('side-$page')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('opens on Cooling and writes nothing by itself', (tester) async {
    final sim = await start(tester);
    expect(find.text('Cooling'), findsWidgets);
    expect(find.text('Quiet'), findsOneWidget);
    expect(find.text('Balanced'), findsWidgets);
    expect(find.text('Cool'), findsOneWidget);
    expect(find.byKey(const ValueKey('demo-banner')), findsOneWidget);
    expect(find.byKey(const ValueKey('admin-banner')), findsNothing);
    expect(find.text('Processor fan'), findsOneWidget);
    await tester.pump(const Duration(seconds: 7));
    expect(sim.log, isEmpty);
    expect(sim.saved, isFalse);
    await finish(tester);
  });

  testWidgets('a fan mode is confirmed, sent once and read back', (
    tester,
  ) async {
    final sim = await start(tester);
    await tester.tap(find.byKey(const ValueKey('fan-mode-0')));
    await tester.pumpAndSettle();
    expect(find.text('Switch the fans to Quiet?'), findsOneWidget);
    expect(sim.log, isEmpty);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(sim.log, isEmpty);

    await tester.tap(find.byKey(const ValueKey('fan-mode-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirm-cooling')));
    await tester.pumpAndSettle();
    expect(sim.log, hasLength(1));
    expect(sim.log.single, startsWith('fan table'));
    expect(readCooling(sim, null).activeMode, 0);
    expect(find.text('The fans are on Quiet'), findsOneWidget);

    // Asked once per run: the next change goes straight through.
    await tester.tap(find.byKey(const ValueKey('fan-mode-2')));
    await tester.pumpAndSettle();
    expect(sim.log, hasLength(2));
    expect(readCooling(sim, null).activeMode, 2);
    await finish(tester);
  });

  testWidgets('a power preset is applied and shown as running', (tester) async {
    final sim = await start(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('power-LOW POWER')));
    await tester.tap(find.byKey(const ValueKey('power-LOW POWER')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirm-cooling')));
    await tester.pumpAndSettle();
    final limit = readCooling(sim, null).limit!;
    expect((limit.pl1, limit.pl2, limit.tau), (28, 40, 8));
    expect(find.text('Processor power is on Low power'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('a locked power limit leaves the presets unpressable', (
    tester,
  ) async {
    final sim = await start(tester, hw: SimHw(powerLocked: true));
    expect(find.textContaining('locked the power limit'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('power-LOW POWER')));
    await tester.tap(find.byKey(const ValueKey('power-LOW POWER')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('confirm-cooling')), findsNothing);
    expect(sim.log, isEmpty);
    await finish(tester);
  });

  testWidgets('lights: a colour, a style and all off reach the firmware', (
    tester,
  ) async {
    final sim = await start(tester);
    await go(tester, 'lights');
    expect(find.text('Power button'), findsWidgets);
    expect(find.text('Skull'), findsOneWidget);
    expect(find.text('Front light 3'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('swatch-Red')));
    await tester.pumpAndSettle();
    expect(readLeds(sim, null).zones.first.rgb, 0xFF0000);

    await tester.tap(find.byKey(const ValueKey('light-item-1-2')));
    await tester.pumpAndSettle();
    final power = readLeds(sim, null).zones.first;
    expect(behaviorNames[power.values[1]!], 'Pulsing');
    // The speed row appears once the light is no longer solid.
    expect(find.text('Speed'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('lights-keep')));
    await tester.pumpAndSettle();
    expect(sim.saved, isTrue);

    await tester.tap(find.byKey(const ValueKey('lights-off')));
    await tester.pumpAndSettle();
    expect(
      readLeds(sim, null).zones.map((z) => z.indicator),
      everyElement(Indicator.off),
    );
    await finish(tester);
  });

  testWidgets('lights: another zone and another state of the computer', (
    tester,
  ) async {
    final sim = await start(tester);
    await go(tester, 'lights');
    await tester.tap(find.byKey(const ValueKey('zone-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('light-group-When asleep')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('swatch-Green')));
    await tester.pumpAndSettle();
    final skull = readLeds(sim, null).zones[1];
    expect(skull.name, 'Skull');
    // Items 9 to 11 are the asleep colour; the lit colour is untouched.
    expect(
      (skull.values[9], skull.values[10], skull.values[11]),
      (0x00, 0xC8, 0x53),
    );
    expect(skull.rgb, 0xc96a4b);
    await finish(tester);
  });

  testWidgets('without administrator rights it says so and reads only', (
    tester,
  ) async {
    final sim = await start(tester, hw: SimHw(elevated: false));
    expect(find.byKey(const ValueKey('admin-banner')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('fan-mode-0')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('confirm-cooling')), findsNothing);
    expect(sim.log, isEmpty);

    // In the demo, the button stands in for the Windows prompt.
    await tester.tap(find.text('Restart as administrator'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('admin-banner')), findsNothing);
    await finish(tester);
  });

  testWidgets('a computer without the NUC firmware gets plain words', (
    tester,
  ) async {
    await start(tester, hw: SimHw(hasFirmware: false, driverPresent: false));
    expect(find.text('Quiet'), findsNothing);
    await go(tester, 'lights');
    expect(find.byKey(const ValueKey('lights-keep')), findsNothing);
    expect(find.textContaining('firmware'), findsWidgets);
    await go(tester, 'monitor');
    expect(find.text('Processor load'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('monitor and report show what was read', (tester) async {
    final sim = await start(tester);
    await go(tester, 'monitor');
    expect(find.text('Processor load'), findsOneWidget);
    expect(find.text('NVIDIA GeForce RTX 2060'), findsOneWidget);
    expect(find.text('C:'), findsOneWidget);

    await go(tester, 'report');
    await tester.tap(find.byKey(const ValueKey('report-read')));
    await tester.pumpAndSettle();
    final text = tester.widget<SelectableText>(
      find.byKey(const ValueKey('report-text')),
    );
    expect(text.data, contains('Ember 0.1.0 hardware report'));
    expect(text.data, contains('== Lights =='));
    expect(sim.log, isEmpty);
    await finish(tester);
  });

  testWidgets('narrow window: the sidebar opens over the page', (tester) async {
    await start(tester, size: const Size(700, 800));
    expect(find.byKey(const ValueKey('side-lights')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('sidebar-toggle')));
    await tester.pumpAndSettle();
    await go(tester, 'lights');
    expect(find.byKey(const ValueKey('side-lights')), findsNothing);
    expect(find.text('Keep after restart'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('search and settings open from the keyboard rows', (
    tester,
  ) async {
    await start(tester);
    await tester.tap(find.byKey(const ValueKey('side-settings')));
    await tester.pumpAndSettle();
    expect(find.text('Theme'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('theme-ThemeChoice.dark')));
    await tester.pumpAndSettle();
    expect(
      FluentTheme.of(tester.element(find.text('Theme'))).brightness,
      Brightness.dark,
    );
    await finish(tester);
  });

  testWidgets('a helper that will not load is explained', (tester) async {
    await start(tester, startupProblem: 'ember_hw.dll was not found');
    expect(find.text('Ember could not start'), findsOneWidget);
    expect(find.text('ember_hw.dll was not found'), findsOneWidget);
    await finish(tester);
  });
}
