// What the app shows when the computer is slow to answer or does not answer
// at all: never a ring that turns for good, never numbers that have quietly
// stopped, and controls that come back.
import 'dart:async';

import 'package:ember/app_settings.dart';
import 'package:ember/hub.dart';
import 'package:ember/hw/cooling.dart';
import 'package:ember/hw/monitor.dart';
import 'package:ember/hw/sim.dart';
import 'package:ember/ui/theme.dart';
import 'package:ember/ui/widgets/common.dart';
import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

Future<void> _forever() => Completer<void>().future;

void main() {
  testWidgets('the load line is drawn again for new numbers, not for a new '
      'list of the same ones', (tester) async {
    CustomPainter painter() => tester
        .widget<CustomPaint>(
          find.descendant(
            of: find.byType(Sparkline),
            matching: find.byType(CustomPaint),
          ),
        )
        .painter!;
    Future<void> show(List<double> values) =>
        tester.pumpWidget(FluentApp(home: Center(child: Sparkline(values))));
    await show(<double>[1, 2, 3]);
    final first = painter();
    await show(<double>[1, 2, 3]);
    expect(painter().shouldRepaint(first), isFalse);
    await show(<double>[1, 2, 4]);
    expect(painter().shouldRepaint(first), isTrue);
    await show(<double>[1, 2, 3, 4]);
    expect(painter().shouldRepaint(first), isTrue);
  });

  testWidgets('usb screen: brightness follows the hand and is saved once, '
      'when it lets go', (tester) async {
    final settings = AppSettings.memory();
    var saved = 0;
    settings.addListener(() => saved++);
    await start(tester, size: const Size(1280, 1100), settings: settings);
    await go(tester, 'screen');
    final slider = find.byKey(const ValueKey('screen-brightness'));
    await tester.ensureVisible(slider);
    await tester.pump();
    expect(find.text('60 %'), findsOneWidget);

    final box = tester.getRect(slider);
    final hand = await tester.startGesture(
      box.centerLeft + const Offset(20, 0),
    );
    for (var i = 1; i <= 8; i++) {
      await hand.moveBy(const Offset(20, 0));
      await tester.pump();
    }
    // The number moved with the hand; nothing has been saved yet.
    expect(find.text('60 %'), findsNothing);
    expect(saved, 0);
    expect(settings.screenBrightness, 60);

    await hand.up();
    await tester.pump();
    expect(saved, 1);
    expect(settings.screenBrightness, isNot(60));
    expect(find.text('${settings.screenBrightness} %'), findsOneWidget);

    // The keys do the same: saved when the key comes up.
    final before = settings.screenBrightness;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(saved, 1);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(saved, 2);
    expect(settings.screenBrightness, before + 3);
    await finish(tester);
  });

  testWidgets('fans and power that do not answer: the page says so and '
      'offers to read again', (tester) async {
    final backend = SimBackend()
      ..stall = (task) => task == readCooling ? _forever() : null;
    await start(tester, backend: backend, settle: false);
    // Reading: a ring, for as long as the read has to answer.
    expect(find.byType(ProgressRing), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    expect(find.byType(ProgressRing), findsOneWidget);

    // Its time is up.
    await tester.pump(const Duration(seconds: 12));
    await tester.pump();
    expect(find.byType(ProgressRing), findsNothing);
    expect(find.byKey(const ValueKey('cooling-unread')), findsOneWidget);
    expect(find.textContaining('did not answer'), findsOneWidget);

    // The rest of the app is there: the lights were read.
    await go(tester, 'lights');
    expect(find.byKey(const ValueKey('lights-off')), findsOneWidget);
    await go(tester, 'cooling');

    backend.stall = null;
    await press(tester, 'cooling-read-again');
    expect(find.byKey(const ValueKey('cooling-unread')), findsNothing);
    expect(find.text('Quiet'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('a change that hangs gives the controls back and says why, '
      'until it is closed', (tester) async {
    final backend = SimBackend();
    await start(tester, backend: backend);
    backend.stall = (task) => task == setFanMode ? _forever() : null;
    await press(tester, 'fan-mode-0');
    await tester.tap(find.byKey(const ValueKey('confirm-cooling')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 21));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('The fan mode did not change'), findsOneWidget);
    expect(find.textContaining('did not answer'), findsOneWidget);
    expect(backend.hw.log, isEmpty);

    // It is still there a minute later: a change that did not reach the
    // fans is not something to miss.
    await tester.pump(const Duration(seconds: 60));
    expect(find.text('The fan mode did not change'), findsOneWidget);

    // The cards can be pressed again.
    backend.stall = null;
    await press(tester, 'fan-mode-0');
    await tester.pump(const Duration(milliseconds: 300));
    expect(backend.hw.log, hasLength(1));
    expect(find.text('The fan mode did not change'), findsNothing);
    await finish(tester);
  });

  testWidgets('numbers that stop arriving are said to be old', (tester) async {
    final backend = SimBackend();
    await start(tester, backend: backend);
    await go(tester, 'monitor');
    expect(find.byKey(const ValueKey('stale-note')), findsNothing);

    backend.stall = (task) => task == readMonitor ? _forever() : null;
    // Two readings in a row get no answer, each after its eight seconds.
    await tester.pump(const Duration(seconds: 11));
    expect(find.byKey(const ValueKey('stale-note')), findsNothing);
    await tester.pump(const Duration(seconds: 11));
    await tester.pump();
    expect(find.byKey(const ValueKey('stale-note')), findsOneWidget);
    expect(
      find.textContaining('could not read this computer since'),
      findsOneWidget,
    );
    // The last numbers stay on the page.
    expect(find.text('Processor load'), findsOneWidget);

    // The same on Cooling.
    await go(tester, 'cooling');
    expect(find.byKey(const ValueKey('stale-note')), findsOneWidget);

    backend.stall = null;
    await tester.pump(const Duration(seconds: 11));
    await tester.pump();
    expect(find.byKey(const ValueKey('stale-note')), findsNothing);
    await finish(tester);
  });

  testWidgets('a new reading builds the numbers again, not the page', (
    tester,
  ) async {
    await start(tester);
    await go(tester, 'monitor');
    final frame = tester.element(find.byType(PaperPage));
    var pageBuilds = 0;
    // The page's frame is an element that stays; count how often it is
    // asked to build while readings arrive.
    final seen = <String>{};
    String load() => tester
        .widget<Text>(
          find.descendant(
            of: find.widgetWithText(Stat, 'Processor load'),
            matching: find.byWidgetPredicate(
              (w) => w is Text && RegExp(r'^\d+$').hasMatch(w.data ?? ''),
            ),
          ),
        )
        .data!;
    final before = tester.widget<PaperPage>(find.byType(PaperPage));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(seconds: 2));
      seen.add(load());
      if (!identical(
        tester.widget<PaperPage>(find.byType(PaperPage)),
        before,
      )) {
        pageBuilds++;
      }
    }
    expect(seen.length, greaterThan(2), reason: 'the number moves');
    expect(pageBuilds, 0, reason: 'the page around it is not built again');
    expect(frame.mounted, isTrue);
    expect(Hub.guardCelsius, 90);
    await finish(tester);
  });
}
