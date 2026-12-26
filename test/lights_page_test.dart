// Every control of the Lights page, on every light, for everything it can
// show, pressed as a person would: each change has to reach the firmware.
import 'package:ember/hw/leds.dart';
import 'package:ember/hw/sim.dart';
import 'package:ember/ui/theme.dart';
import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  for (final lights in SimLights.values) {
    testWidgets('lights: every control of every light does what it says '
        '(${lights.name})', (tester) async {
      final sim = await start(
        tester,
        hw: SimHw(lights: lights),
        size: const Size(1280, 1200),
      );
      await go(tester, 'lights');
      for (final light in readLeds(sim, null).zones) {
        await press(tester, 'zone-${light.type}');
        LedZone now() =>
            readLeds(sim, null).zones.firstWhere((z) => z.type == light.type);
        for (final choice in light.choices) {
          final what = '${light.name}, ${Indicator.name(choice)}';
          if (now().indicator != choice) {
            await press(tester, 'light-shows');
            await tester.tap(find.text(Indicator.name(choice)).last);
            await tester.pumpAndSettle();
          }
          expect(now().indicator, choice, reason: what);
          final groups = {for (final item in now().items) item.group};
          for (final group in groups) {
            if (groups.length > 1) await press(tester, 'light-group-$group');
            for (final item in now().items.where((i) => i.group == group)) {
              await _tryOut(tester, now, item, '$what, ${item.kind.name}');
            }
          }
          expect(find.textContaining('did not change'), findsNothing);
        }
      }
      await finish(tester);
    });
  }
}

/// Gives [item] of the light on the page some values through its control.
Future<void> _tryOut(
  WidgetTester tester,
  LedZone Function() now,
  ItemSpec item,
  String what,
) async {
  final (low, high) = itemRange(item.kind);
  switch (item.kind) {
    case ItemKind.green || ItemKind.blue:
      // With red, as one colour.
      break;
    case ItemKind.red:
      int colour() =>
          now().values[item.index]! << 16 |
          now().values[item.index + 1]! << 8 |
          now().values[item.index + 2]!;
      await press(tester, 'swatch-Teal');
      expect(colour(), 0x00BFA5, reason: what);
      final hex = find.byKey(const ValueKey('light-hex'));
      await tester.ensureVisible(hex);
      await tester.enterText(hex, '123456');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(colour(), 0x123456, reason: what);
    case ItemKind.brightness || ItemKind.frequency:
      final slider = find.byKey(ValueKey('light-item-${item.index}'));
      if (!now().values.containsKey(item.index)) {
        // The one setting that is listed and is not there.
        expect(what, endsWith('Always on, brightness'));
        expect(slider, findsNothing);
        expect(find.textContaining('none for Always on'), findsOneWidget);
        break;
      }
      expect(tester.widget(slider), isA<HandSlider>(), reason: what);
      await tester.ensureVisible(slider);
      await tester.pumpAndSettle();
      final box = tester.getRect(slider).deflate(14);
      for (final share in const [0.0, 1.0, 0.5]) {
        await tester.tapAt(Offset(box.left + box.width * share, box.center.dy));
        await tester.pumpAndSettle();
        expect(
          now().values[item.index],
          closeTo(low + (high - low) * share, 1),
          reason: '$what at $share',
        );
      }
    default:
      for (var value = low; value <= high; value++) {
        await press(tester, 'light-item-${item.index}-$value');
        expect(now().values[item.index], value, reason: what);
      }
  }
}
