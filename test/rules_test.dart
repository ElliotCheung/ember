// Ember's look comes from paper_clay's tokens. These keep it that way: the
// drawings take the theme's ink, and no page grows a colour or a text size
// of its own. The version is held to one place too.
import 'dart:io';

import 'package:ember/hw/leds.dart';
import 'package:ember/ui/art_ink.dart';
import 'package:ember/ui/theme.dart';
import 'package:ember/version.dart';
import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  testWidgets('the drawings are inked in the theme\'s own ink', (tester) async {
    for (final brightness in Brightness.values) {
      late Color ink, text;
      await tester.pumpWidget(
        FluentApp(
          theme: buildTheme(brightness),
          home: Builder(
            builder: (context) {
              ink = ArtInk.of(context);
              text = FluentTheme.of(context).typography.body!.color!;
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(ink, text, reason: '$brightness');
    }
  });

  test('one version', () {
    expect(
      File('pubspec.yaml').readAsStringSync(),
      contains('\nversion: $appVersion+'),
    );
  });

  test('no page has a colour or a text size of its own', () {
    // Where raw values are allowed: the one file that names Ember's own,
    // and the USB screen's picture, which is drawn with no theme at all.
    const allowed = {'art_ink.dart', 'screen_panel.dart'};
    final raw = RegExp(r'Color\((\w+ \? )?0x|Color\.fromARGB|fontSize\s*:');
    final found = <String>[];
    for (final file in Directory(
      'lib/ui',
    ).listSync(recursive: true).whereType<File>()) {
      final name = file.uri.pathSegments.last;
      if (!name.endsWith('.dart') || allowed.contains(name)) continue;
      for (final (i, line) in file.readAsLinesSync().indexed) {
        if (raw.hasMatch(line)) found.add('$name:${i + 1}: ${line.trim()}');
      }
    }
    expect(found, isEmpty);
  });

  testWidgets('lights: brightness is the drawn slider, and writes once when '
      'the key comes up', (tester) async {
    final sim = await start(tester, size: const Size(1280, 1100));
    await go(tester, 'lights');
    expect(find.byType(Slider), findsNothing, reason: 'one slider idiom');
    final item = readLeds(
      sim,
      null,
    ).zones.first.items.firstWhere((i) => i.kind == ItemKind.brightness);
    final slider = find.byKey(ValueKey('light-item-${item.index}'));
    expect(tester.widget(slider), isA<HandSlider>());
    final before = readLeds(sim, null).zones.first.values[item.index]!;
    final writes = sim.log.length;

    await tester.ensureVisible(slider);
    await tester.pump();
    await tester.tap(slider);
    await tester.pumpAndSettle();
    final afterTap = readLeds(sim, null).zones.first.values[item.index]!;
    final tapWrites = sim.log.length - writes;
    expect(tapWrites, lessThanOrEqualTo(1));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    // Three steps shown, nothing sent yet.
    expect(sim.log.length - writes, tapWrites);
    expect(find.text('${afterTap - 3}%'), findsOneWidget);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(sim.log.length - writes, tapWrites + 1);
    expect(readLeds(sim, null).zones.first.values[item.index], afterTap - 3);
    expect(before, isNotNull);
    await finish(tester);
  });
}
