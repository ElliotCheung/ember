// After a restart the NUC is on its BIOS settings again. Ember says which
// ones were last chosen and puts them back only when it is told to.
import 'dart:io';

import 'package:ember/app_settings.dart';
import 'package:ember/hub.dart';
import 'package:ember/hw/cooling.dart';
import 'package:ember/hw/sim.dart';
import 'package:ember/ui/desk_widget.dart';
import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

final _notice = find.byKey(const ValueKey('last-choice'));

/// Settings with Quiet and Low power chosen on [sim]'s kind of NUC.
Future<AppSettings> _chosen([AppSettings? into]) async {
  final settings = into ?? AppSettings.memory();
  final hub = Hub(SimBackend(), choices: settings);
  await hub.refresh();
  expect(await hub.chooseFanMode(0), isNull);
  expect(await hub.choosePower('LOW POWER'), isNull);
  hub.dispose();
  return settings;
}

void main() {
  test(
    'what was chosen and read back is kept on disk; a held level is not',
    () async {
      final folder = Directory.systemTemp.createTempSync('ember-choice');
      addTearDown(() => folder.deleteSync(recursive: true));
      final path = '${folder.path}\\settings.json';
      await _chosen(AppSettings.at(path));
      final read = AppSettings.at(path);
      expect(read.fanChoice!.mode, 0);
      expect(read.powerChoice!.name, 'LOW POWER');
      expect((read.powerChoice!.pl1, read.powerChoice!.pl2), (28, 40));

      final backend = SimBackend();
      final hub = Hub(backend, choices: read);
      addTearDown(hub.dispose);
      await hub.refresh();
      final before = File(path).readAsStringSync();
      expect(await hub.holdFans(55), isNull);
      expect(await hub.releaseFans(), isNull);
      expect(File(path).readAsStringSync(), before);

      // Nor is a change that failed.
      backend.hw.powerLocked = true;
      expect(await hub.choosePower('MAX PERFORMANCE'), isNotNull);
      expect(File(path).readAsStringSync(), before);

      hub.forgetLastChoice();
      final after = AppSettings.at(path);
      expect(after.fanChoice, isNull);
      expect(after.powerChoice, isNull);
    },
  );

  testWidgets('after a restart Cooling says so, and applies nothing by '
      'itself', (tester) async {
    final settings = await _chosen();
    final sim = await start(tester, settings: settings);
    expect(_notice, findsOneWidget);
    expect(
      find.textContaining(
        'the fans are on Balanced and processor power matches no preset',
      ),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 30));
    await go(tester, 'monitor');
    await go(tester, 'cooling');
    await press(tester, 'cooling-refresh');
    expect(sim.log, isEmpty);

    // One press puts both back, and the notice has done its work.
    expect(find.text('Put Quiet fans and Low power back'), findsOneWidget);
    await press(tester, 'last-choice-put-back');
    final now = readCooling(sim, null);
    expect(now.activeMode, 0);
    expect(now.activeProfile!.name, 'LOW POWER');
    expect(sim.log, hasLength(2));
    expect(_notice, findsNothing);
    await finish(tester);
  });

  testWidgets('forget takes the notice away and changes nothing', (
    tester,
  ) async {
    final settings = await _chosen();
    final sim = await start(tester, settings: settings);
    await press(tester, 'last-choice-forget');
    expect(_notice, findsNothing);
    expect(sim.log, isEmpty);
    expect(settings.fanChoice, isNull);
    await finish(tester);
  });

  testWidgets('no notice when the computer is on what was chosen, or when '
      'nothing was', (tester) async {
    await start(tester);
    expect(_notice, findsNothing);
    await press(tester, 'fan-mode-2');
    await tester.tap(find.byKey(const ValueKey('confirm-cooling')));
    await tester.pumpAndSettle();
    expect(_notice, findsNothing);
    await finish(tester);
  });

  testWidgets('a preset the firmware lists differently now is not put back', (
    tester,
  ) async {
    final settings = await _chosen();
    settings
      ..fanChoice = const FanChoice(0, '00 01 02')
      ..powerChoice = const PowerChoice('LOW POWER', 25, 40, 8);
    final sim = await start(tester, settings: settings);
    expect(_notice, findsOneWidget);
    expect(find.textContaining('no longer lists'), findsOneWidget);
    expect(find.byKey(const ValueKey('last-choice-put-back')), findsNothing);
    expect(find.byKey(const ValueKey('last-choice-forget')), findsOneWidget);
    expect(sim.log, isEmpty);
    await finish(tester);
  });

  test('the firmware is asked again just before a preset is put back', () {
    final sim = SimHw();
    expect(
      () => putFanModeBack(sim, const FanChoice(0, '00 01 02')),
      throwsA(isA<Exception>()),
    );
    expect(
      () => putPowerBack(sim, const PowerChoice('LOW POWER', 25, 40, 8)),
      throwsA(isA<Exception>()),
    );
    expect(sim.log, isEmpty);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('the notice fits a narrow window at text scale $scale', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final settings = await _chosen();
      await start(tester, settings: settings, size: const Size(700, 700));
      expect(_notice, findsOneWidget);
      expect(tester.takeException(), isNull);
      await finish(tester);
    });
  }

  testWidgets('the widget shows the mode, then the level another window '
      'holds', (tester) async {
    tester.view.physicalSize = const Size(300, 176);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final sim = SimHw();
    await tester.pumpWidget(
      DeskWidgetApp(settings: AppSettings.memory(), backend: SimBackend(sim)),
    );
    await tester.pump(const Duration(seconds: 3));
    String fans() =>
        tester.widget<Text>(find.byKey(const ValueKey('widget-fans'))).data!;
    expect(fans(), 'Fans on Balanced');
    setFanLevel(sim, 45);
    for (var i = 0; i < 7; i++) {
      await tester.pump(const Duration(seconds: 2));
    }
    expect(fans(), 'Fans held at 45 %');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
  });
}
