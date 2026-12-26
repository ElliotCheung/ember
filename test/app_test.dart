import 'package:ember/app_settings.dart';
import 'package:ember/hw/cooling.dart';
import 'package:ember/hw/leds.dart';
import 'package:ember/hw/sim.dart';
import 'package:ember/launch.dart';
import 'package:ember/screen/control.dart';
import 'package:ember/ui/desk_widget.dart';
import 'package:ember/ui/theme.dart';
import 'package:ember/ui/widgets/case_picture.dart';
import 'package:ember/ui/widgets/fan_art.dart';
import 'package:ember/version.dart';
import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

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
    await press(tester, 'fan-mode-0');
    expect(find.text('Switch the fans to Quiet?'), findsOneWidget);
    expect(sim.log, isEmpty);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(sim.log, isEmpty);

    await press(tester, 'fan-mode-0');
    await tester.tap(find.byKey(const ValueKey('confirm-cooling')));
    await tester.pumpAndSettle();
    expect(sim.log, hasLength(1));
    expect(sim.log.single, startsWith('fan table'));
    expect(readCooling(sim, null).activeMode, 0);
    expect(find.text('The fans are on Quiet'), findsOneWidget);

    // Asked once per run: the next change goes straight through.
    await press(tester, 'fan-mode-2');
    expect(sim.log, hasLength(2));
    expect(readCooling(sim, null).activeMode, 2);
    await finish(tester);
  });

  testWidgets('a fan level is confirmed, held, shown and let go', (
    tester,
  ) async {
    final sim = await start(tester);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('fan-level-now'))).data,
      'Automatic',
    );
    expect(
      tester
          .widget<Button>(find.byKey(const ValueKey('fan-release')))
          .onPressed,
      isNull,
    );

    // The arrow keys move the drawn slider, and it stops at both ends.
    final slider = find.byKey(const ValueKey('fan-level-slider'));
    await tester.ensureVisible(slider);
    await tester.pumpAndSettle();
    await tester.tap(slider);
    await tester.pumpAndSettle();
    String pick() => tester
        .widget<Text>(find.byKey(const ValueKey('fan-level-pick')))
        .textSpan!
        .toPlainText();
    // A click in the middle lands near the middle of 30 to 99.
    expect(int.parse(pick().split(' ').first), inInclusiveRange(62, 67));
    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.pumpAndSettle();
    expect(pick(), '30 %');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(pick(), '30 %');
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(pick(), '99 %');
    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
    await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(pick(), '52 %');
    expect(sim.log, isEmpty);

    await press(tester, 'fan-hold');
    expect(find.text('Hold the fans at 52%?'), findsOneWidget);
    expect(sim.log, isEmpty);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(sim.log, isEmpty);

    await press(tester, 'fan-hold');
    await tester.tap(find.byKey(const ValueKey('confirm-hold')));
    await tester.pumpAndSettle();
    expect(sim.log, hasLength(1));
    expect(sim.log.single, startsWith('fan table'));
    var now = readCooling(sim, null);
    expect(now.fanLevel, 52);
    expect(now.activeMode, 1);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('fan-level-now'))).data,
      'Held at 52%',
    );
    expect(find.text('The fans are held at 52%'), findsOneWidget);
    expect(find.byKey(const ValueKey('fan-held-note')), findsOneWidget);
    // No mode is shown as running while the fans ignore its curve.
    expect(find.text('Running now'), findsNothing);
    expect(find.text('Held at 52%'), findsWidgets);

    await press(tester, 'fan-release');
    expect(sim.log, hasLength(2));
    now = readCooling(sim, null);
    expect(now.fixedSpeed, isFalse);
    expect(now.activeMode, 1);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('fan-level-now'))).data,
      'Automatic',
    );
    expect(find.byKey(const ValueKey('fan-held-note')), findsNothing);

    // Asked once per run, and a mode lets go of a level as well.
    await press(tester, 'fan-hold');
    expect(sim.log, hasLength(3));
    expect(readCooling(sim, null).fanLevel, 52);
    await press(tester, 'fan-mode-2');
    await tester.tap(find.byKey(const ValueKey('confirm-cooling')));
    await tester.pumpAndSettle();
    now = readCooling(sim, null);
    expect(now.fixedSpeed, isFalse);
    expect(now.activeMode, 2);
    await finish(tester);
  });

  testWidgets('a held fan level is let go when the NUC runs hot', (
    tester,
  ) async {
    final sim = await start(tester);
    await press(tester, 'fan-hold');
    await tester.tap(find.byKey(const ValueKey('confirm-hold')));
    await tester.pumpAndSettle();
    expect(readCooling(sim, null).fanLevel, 60);
    await tester.pump(const Duration(seconds: 5));
    expect(readCooling(sim, null).fanLevel, 60);
    expect(find.byKey(const ValueKey('fan-guard')), findsNothing);

    // It keeps watching on another page too.
    await go(tester, 'lights');
    sim.gpuCelsius = 96;
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 2));
    expect(readCooling(sim, null).fixedSpeed, isFalse);
    await go(tester, 'cooling');
    expect(find.byKey(const ValueKey('fan-guard')), findsOneWidget);
    expect(find.textContaining('96 °C'), findsWidgets);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('fan-level-now'))).data,
      'Automatic',
    );
    await press(tester, 'fan-guard-ok');
    expect(find.byKey(const ValueKey('fan-guard')), findsNothing);
    await finish(tester);
  });

  testWidgets('a level cannot be held where the fans are read only', (
    tester,
  ) async {
    final sim = await start(tester, hw: SimHw(ec: EcKind.nuc23));
    await tester.ensureVisible(find.byKey(const ValueKey('fan-level')));
    await tester.pumpAndSettle();
    await press(tester, 'fan-hold');
    expect(find.byKey(const ValueKey('confirm-hold')), findsNothing);
    expect(sim.log, isEmpty);
    await finish(tester);
  });

  testWidgets('the drawn fans turn, and stand still when asked to', (
    tester,
  ) async {
    await start(tester);
    Iterable<double> angles() => tester
        .widgetList<Transform>(
          find.descendant(
            of: find.byType(FanSketch),
            matching: find.byType(Transform),
          ),
        )
        .map((t) => t.transform.storage[1]);
    expect(find.byType(FanSketch), findsNWidgets(2));
    expect(find.byType(ThermoSketch), findsWidgets);
    final still = angles().toList();
    await tester.pump(const Duration(milliseconds: 300));
    expect(angles().toList(), still);

    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final first = angles().toList();
    // A stop-frame film: one drawing is held for a tenth of a second, so
    // nothing moves between two drawings.
    await tester.pump(const Duration(milliseconds: 40));
    expect(angles().toList(), first);
    await tester.pump(const Duration(milliseconds: 60));
    expect(angles().toList(), isNot(first));

    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final stopped = angles().toList();
    await tester.pump(const Duration(milliseconds: 300));
    expect(angles().toList(), stopped);
    await finish(tester);
  });

  test('a drawn fan steps round faster for a faster fan, never backwards', () {
    expect(turnsFor(0), 0);
    expect(turnsFor(3000), greaterThan(turnsFor(1200)));
    // Seven blades: a step of half a blade or more between two drawings
    // would read as turning the other way.
    for (var rpm = 1; rpm < 20000; rpm += 50) {
      final step = 360 * turnsFor(rpm) / fanFramesPerSecond;
      expect(step, greaterThan(0));
      expect(step, lessThan(360 / 7 / 2));
    }
  });

  testWidgets('a power preset is applied and shown as running', (tester) async {
    final sim = await start(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('power-LOW POWER')));
    await press(tester, 'power-LOW POWER');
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
    await press(tester, 'power-LOW POWER');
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

    await press(tester, 'swatch-Red');
    expect(readLeds(sim, null).zones.first.rgb, 0xFF0000);

    await press(tester, 'light-item-1-2');
    final power = readLeds(sim, null).zones.first;
    expect(behaviorNames[power.values[1]!], 'Pulsing');
    // The speed row appears once the light is no longer solid.
    expect(find.text('Speed'), findsOneWidget);

    await press(tester, 'lights-keep');
    expect(sim.saved, isTrue);

    final before = readLeds(sim, null).zones.map((z) => z.indicator).toList();
    await press(tester, 'lights-off');
    expect(
      readLeds(sim, null).zones.map((z) => z.indicator),
      everyElement(Indicator.off),
    );
    // The way back is where the button was.
    await press(tester, 'lights-back');
    expect(readLeds(sim, null).zones.map((z) => z.indicator), before);
    expect(find.byKey(const ValueKey('lights-off')), findsOneWidget);
    await finish(tester);
  });

  testWidgets('lights: the skull always on, with what the firmware has there', (
    tester,
  ) async {
    final sim = await start(tester);
    await go(tester, 'lights');
    await press(tester, 'zone-2');
    await press(tester, 'light-shows');
    await tester.tap(find.text('Always on').last);
    await tester.pumpAndSettle();
    expect(find.text('Skull did not change'), findsNothing);
    expect(
      find.text('Stays lit in the colour and style you pick'),
      findsOneWidget,
    );
    // It is Solid from the start, so there is no speed to set.
    expect(find.text('Speed'), findsNothing);
    // No slider for a brightness that cannot be set, and why.
    expect(find.byType(HandSlider), findsNothing);
    expect(find.textContaining('none for Always on'), findsOneWidget);

    await press(tester, 'swatch-Violet');
    expect(readLeds(sim, null).zones[1].rgb, 0x7C4DFF);
    await press(tester, 'light-item-1-1');
    final skull = readLeds(sim, null).zones[1];
    expect(behaviorNames[skull.first(ItemKind.behavior)!], 'Breathing');
    expect(find.text('Speed'), findsOneWidget);
    // All five lights are still there.
    for (final type in [0, 2, 4, 5, 6]) {
      expect(find.byKey(ValueKey('zone-$type')), findsOneWidget);
    }
    await finish(tester);
  });

  testWidgets('lights: a style nobody has picked is not shown as picked', (
    tester,
  ) async {
    final sim = await start(
      tester,
      hw: SimHw(showing: {2: Indicator.software}),
    );
    await go(tester, 'lights');
    await press(tester, 'zone-2');
    expect(find.textContaining('Not set yet'), findsOneWidget);
    await press(tester, 'light-item-1-0');
    expect(find.textContaining('Not set yet'), findsNothing);
    expect(readLeds(sim, null).zones[1].first(ItemKind.behavior), 0);
    await finish(tester);
  });

  testWidgets('lights: green to red has no colour to pick', (tester) async {
    await start(tester);
    await go(tester, 'lights');
    await press(tester, 'zone-6');
    expect(find.text('Green to red'), findsOneWidget);
    expect(find.text('Colour'), findsNothing);
    await press(tester, 'light-item-0-1');
    expect(find.text('Colour'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('lights: what a light shows changes, and the page follows', (
    tester,
  ) async {
    final sim = await start(tester);
    await go(tester, 'lights');
    await press(tester, 'light-shows');
    await tester.tap(find.text('Drive activity').last);
    await tester.pumpAndSettle();
    expect(sim.log, ['led 0 indicator 1']);
    expect(readLeds(sim, null).zones.first.indicator, Indicator.drive);
    expect(find.text('Power button did not change'), findsNothing);
    expect(find.text('Flickers as the drives read and write'), findsOneWidget);

    await press(tester, 'light-shows');
    await tester.tap(find.text('Network activity').last);
    await tester.pumpAndSettle();
    expect(readLeds(sim, null).zones.first.indicator, Indicator.network);
    expect(find.text('Power button did not change'), findsNothing);
    expect(find.text('Flickers with wired network traffic'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('lights: a change the firmware does not make is said plainly', (
    tester,
  ) async {
    final sim = await start(tester, hw: SimHw(deafLights: true));
    await go(tester, 'lights');
    await press(tester, 'light-shows');
    await tester.tap(find.text('Drive activity').last);
    await tester.pumpAndSettle();
    expect(sim.log, ['led 0 indicator 1']);
    expect(find.text('Power button did not change'), findsOneWidget);
    // The page still shows what the firmware says the light is doing.
    expect(
      find.text('Follows whether the computer is on, asleep or in standby'),
      findsOneWidget,
    );
    await finish(tester);
  });

  testWidgets('lights: another zone and another state of the computer', (
    tester,
  ) async {
    final sim = await start(tester, hw: SimHw(lights: SimLights.specification));
    await go(tester, 'lights');
    await press(tester, 'zone-2');
    await press(tester, 'light-group-When asleep');
    await press(tester, 'swatch-Green');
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
    await press(tester, 'fan-mode-0');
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
    expect(text.data, contains('Ember $appVersion hardware report'));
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
    await tester.tap(find.byKey(const ValueKey('theme-ThemeMode.dark')));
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

  testWidgets('lights: the case picture shows each light and picks one', (
    tester,
  ) async {
    final sim = await start(tester);
    await go(tester, 'lights');
    // The pretend NUC lists five lights; the drawing has those and no more.
    for (final type in [0, 2, 4, 5, 6]) {
      expect(find.byKey(ValueKey('case-zone-$type')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('case-zone-1')), findsNothing);
    expect(find.byKey(const ValueKey('case-zone-3')), findsNothing);

    // The lights sit where Intel draws them: three small front lights in a
    // row, one to three from the left, and the power button to their right
    // and a little lower. The skull is on the lid, above them all.
    Rect at(int type) =>
        tester.getRect(find.byKey(ValueKey('case-zone-$type')));
    for (final type in [4, 5, 6]) {
      expect(at(type).width, lessThan(30));
      expect(at(type).center.dy, at(4).center.dy);
    }
    expect(at(4).center.dx, lessThan(at(5).center.dx));
    expect(at(5).center.dx, lessThan(at(6).center.dx));
    expect(at(6).right, lessThan(at(0).left));
    expect(at(0).center.dy, greaterThan(at(4).center.dy));
    expect(at(2).bottom, lessThan(at(4).top));
    // The drawing has no place for a drive light, and says so itself.
    expect(CasePicture.places(1), isFalse);
    expect(CasePicture.places(4), isTrue);

    // Picking the skull in the drawing opens its settings below.
    await tester.tap(find.byKey(const ValueKey('case-zone-2')));
    await tester.pumpAndSettle();
    expect(tester.widget<CasePicture>(find.byType(CasePicture)).selected, 2);
    expect(find.text('Skull'), findsNWidgets(2));
    await press(tester, 'swatch-Blue');
    expect(readLeds(sim, null).zones[1].rgb, 0x0066FF);
    // The drawing is given what the firmware now says.
    final shown = tester
        .widget<CasePicture>(find.byType(CasePicture))
        .zones
        .firstWhere((zone) => zone.type == 2);
    expect(litColor(shown, const Color(0xFF000000)), const Color(0xFF0066FF));
    await finish(tester);
  });

  testWidgets('lights: a breathing light breathes in the picture', (
    tester,
  ) async {
    await start(tester);
    // Windows allows animation here, unlike in the other tests.
    tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
    await tester.tap(find.byKey(const ValueKey('side-lights')));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.hasRunningAnimations, isTrue);
    // Leaving the page stops it.
    await tester.tap(find.byKey(const ValueKey('side-cooling')));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(CasePicture), findsNothing);
    await finish(tester);
  });

  testWidgets('monitor: the button starts the desktop widget', (tester) async {
    final asked = <List<String>>[];
    final usual = launchEmber;
    launchEmber = (arguments) async => asked.add(arguments);
    addTearDown(() => launchEmber = usual);
    await start(tester);
    await go(tester, 'monitor');
    await tester.tap(find.byKey(const ValueKey('monitor-widget')));
    await tester.pumpAndSettle();
    expect(asked, [
      ['--widget', '--demo'],
    ]);
    await finish(tester);
  });

  testWidgets('the desktop widget shows the readings and only reads', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(300, 176);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final asked = <List<String>>[];
    final usual = launchEmber;
    launchEmber = (arguments) async => asked.add(arguments);
    addTearDown(() => launchEmber = usual);
    final sim = SimHw();
    await tester.pumpWidget(
      DeskWidgetApp(settings: AppSettings.memory(), backend: SimBackend(sim)),
    );
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('Processor'), findsOneWidget);
    expect(find.text('Temperature'), findsOneWidget);
    expect(find.text('Memory'), findsOneWidget);
    expect(find.text('Graphics'), findsOneWidget);
    expect(find.text('Fan'), findsOneWidget);
    final load = tester.widget<Text>(find.byKey(const ValueKey('widget-load')));
    expect(load.textSpan!.toPlainText(), matches(RegExp(r'^\d+ %$')));
    expect(sim.log, isEmpty);

    await tester.tap(find.byKey(const ValueKey('widget-open')));
    await tester.pump();
    expect(asked, [
      ['--demo'],
    ]);
    // Closing and dragging ask the window, which a test does not have.
    await tester.tap(find.byKey(const ValueKey('widget-close')));
    await tester.drag(find.text('Processor'), const Offset(30, 10));
    await tester.pump(const Duration(seconds: 1));
    expect(sim.log, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
  });
  testWidgets('usb screen: one switch starts it, and it says how it stands', (
    tester,
  ) async {
    final control = PretendScreenControl();
    final usual = screenControlFor;
    screenControlFor = (_) => control;
    addTearDown(() => screenControlFor = usual);
    final settings = AppSettings.memory();
    final sim = await start(
      tester,
      size: const Size(1280, 1100),
      settings: settings,
    );
    await go(tester, 'screen');
    expect(find.text('USB screen'), findsWidgets);
    expect(find.byKey(const ValueKey('screen-preview')), findsOneWidget);
    String standing() => tester
        .widget<Text>(
          find.descendant(
            of: find.byKey(const ValueKey('screen-standing')),
            matching: find.byType(Text),
          ),
        )
        .data!;
    String detail() =>
        tester.widget<Text>(find.byKey(const ValueKey('screen-detail'))).data!;
    expect(standing(), 'Off');
    expect(detail(), contains('Nothing is sent'));

    await press(tester, 'screen-on');
    expect(settings.screenOn, isTrue);
    expect(control.starts, 1);
    expect(standing(), 'Showing');
    expect(detail(), contains('COM7'));

    await press(tester, 'screen-flip');
    expect(settings.screenFlipped, isTrue);

    await press(tester, 'screen-on');
    expect(settings.screenOn, isFalse);
    expect(control.stops, 1);
    expect(standing(), 'Off');
    // Nothing on this page reaches the NUC's own hardware.
    expect(sim.log, isEmpty);
    await finish(tester);
  });

  testWidgets(
    'usb screen: switched on but not running, Ember starts it again',
    (tester) async {
      final control = PretendScreenControl();
      final usual = screenControlFor;
      screenControlFor = (_) => control;
      addTearDown(() => screenControlFor = usual);
      // As after an update of Ember, which closes the screen's program.
      final settings = AppSettings.memory(screenOn: true);
      await start(tester, settings: settings);
      expect(control.starts, 1);
      await go(tester, 'screen');
      expect(control.starts, 1);
      expect(settings.screenOn, isTrue);
      await finish(tester);
    },
  );

  testWidgets('usb screen: switched off, opening Ember starts nothing', (
    tester,
  ) async {
    final control = PretendScreenControl();
    final usual = screenControlFor;
    screenControlFor = (_) => control;
    addTearDown(() => screenControlFor = usual);
    await start(tester, settings: AppSettings.memory());
    await go(tester, 'screen');
    expect(control.starts, 0);
    await finish(tester);
  });

  testWidgets('usb screen: a start that fails leaves it off and says why', (
    tester,
  ) async {
    final usual = screenControlFor;
    screenControlFor = (_) => _Broken();
    addTearDown(() => screenControlFor = usual);
    final settings = AppSettings.memory();
    await start(tester, settings: settings);
    await go(tester, 'screen');
    await press(tester, 'screen-on');
    expect(settings.screenOn, isFalse);
    expect(find.text('The USB screen could not be started'), findsOneWidget);
    await finish(tester);
  });
}

class _Broken extends PretendScreenControl {
  @override
  Future<void> start() async => throw StateError('Windows said no');
}
