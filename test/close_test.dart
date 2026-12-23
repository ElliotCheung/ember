// Closing the window while a fan level is held: it asks, it does not close
// on a level it could not let go of, and the end of a Windows session lets
// go without asking.
import 'dart:async';

import 'package:ember/hw/cooling.dart';
import 'package:ember/hw/raw.dart';
import 'package:ember/hw/sim.dart';
import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

final _question = find.byKey(const ValueKey('close-question'));

void main() {
  testWidgets('the runner is asked to wait only while a level is held', (
    tester,
  ) async {
    final runner = PretendRunner(tester);
    await start(tester);
    expect(runner.asks, isFalse);
    await hold(tester);
    expect(runner.asks, isTrue);
    await press(tester, 'fan-release');
    expect(runner.asks, isFalse);
    await finish(tester);
  });

  testWidgets('cancel leaves the window and the level', (tester) async {
    final runner = PretendRunner(tester);
    final sim = await start(tester);
    await hold(tester);
    final answered = runner.tell('closeAsked');
    await tester.pumpAndSettle();
    expect(_question, findsOneWidget);
    expect(find.textContaining('held at 60 %. With Ember'), findsOneWidget);
    // Pressed again meanwhile: one question is enough.
    unawaited(runner.tell('closeAsked'));
    await tester.pumpAndSettle();
    expect(_question, findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('close-cancel')));
    await tester.pumpAndSettle();
    await answered;
    expect(_question, findsNothing);
    expect(runner.closed, isFalse);
    expect(readCooling(sim, null).fanLevel, 60);
    await finish(tester);
  });

  testWidgets('Enter changes nothing: Ember stays open and holds', (
    tester,
  ) async {
    final runner = PretendRunner(tester);
    final sim = await start(tester);
    await hold(tester);
    unawaited(runner.tell('closeAsked'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(readCooling(sim, null).fixedSpeed, isTrue);
    expect(runner.closed, isFalse);
    await finish(tester);
  });

  testWidgets('keep holding closes and writes nothing', (tester) async {
    final runner = PretendRunner(tester);
    final sim = await start(tester);
    await hold(tester);
    final writes = sim.log.length;
    unawaited(runner.tell('closeAsked'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('close-hold')));
    await tester.pumpAndSettle();
    expect(runner.closed, isTrue);
    expect(sim.log, hasLength(writes));
    expect(readCooling(sim, null).fanLevel, 60);
    await finish(tester);
  });

  testWidgets('fans that cannot be handed back keep the window open, and it '
      'says so', (tester) async {
    final runner = PretendRunner(tester);
    final backend = SimBackend();
    await start(tester, backend: backend);
    await hold(tester);
    backend.fault = (task) => task == releaseFanLevel
        ? const HwException('The driver refused the request')
        : null;
    unawaited(runner.tell('closeAsked'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('close-release')));
    await tester.pumpAndSettle();
    expect(runner.closed, isFalse);
    expect(
      find.text('The fans are still held, so Ember stays open'),
      findsOneWidget,
    );
    expect(readCooling(backend.hw, null).fanLevel, 60);

    // And it can be closed after that.
    backend.fault = null;
    unawaited(runner.tell('closeAsked'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('close-release')));
    await tester.pumpAndSettle();
    expect(runner.closed, isTrue);
    expect(readCooling(backend.hw, null).fixedSpeed, isFalse);
    await finish(tester);
  });

  testWidgets('closing while a level is just being taken waits to see', (
    tester,
  ) async {
    final runner = PretendRunner(tester);
    final backend = SimBackend();
    await start(tester, backend: backend);
    final slow = Completer<void>();
    backend.stall = (task) => task == setFanLevel ? slow.future : null;
    await press(tester, 'fan-hold');
    await tester.tap(find.byKey(const ValueKey('confirm-hold')));
    await tester.pump(const Duration(milliseconds: 500));
    expect(runner.asks, isTrue);
    unawaited(runner.tell('closeAsked'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(_question, findsNothing);
    expect(runner.closed, isFalse);
    slow.complete();
    await tester.pumpAndSettle();
    expect(_question, findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('close-cancel')));
    await tester.pumpAndSettle();
    await finish(tester);
  });

  testWidgets('the end of the session lets go without a question', (
    tester,
  ) async {
    final runner = PretendRunner(tester);
    final sim = await start(tester);
    await hold(tester);
    var answered = false;
    unawaited(runner.tell('sessionEnding').then((_) => answered = true));
    await tester.pump();
    await tester.pump();
    expect(_question, findsNothing);
    expect(readCooling(sim, null).fixedSpeed, isFalse);
    expect(answered, isTrue, reason: 'Windows waits for this answer');
    await finish(tester);
  });

  testWidgets('the end of the session writes nothing when no level is held', (
    tester,
  ) async {
    final runner = PretendRunner(tester);
    final sim = await start(tester);
    unawaited(runner.tell('sessionEnding'));
    await tester.pumpAndSettle();
    expect(sim.log, isEmpty);
    await finish(tester);
  });
}
