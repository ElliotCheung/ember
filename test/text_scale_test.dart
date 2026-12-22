// Windows lets a person make text larger (Settings > Accessibility > Text
// size). Every page is built at 100, 150 and 200 percent, in a wide window
// and a narrow one: nothing may overflow, and the text must really grow.
import 'package:ember/app_settings.dart';
import 'package:ember/hw/sim.dart';
import 'package:ember/ui/desk_widget.dart';
import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

final _caught = <FlutterErrorDetails>[];

/// Collects what goes wrong while building for the length of a test, in
/// place of failing at the first: an overflow then names its row.
void _collect() {
  final usual = FlutterError.onError;
  _caught.clear();
  // Only what layout and painting report. Anything else, a failed
  // expectation among it, goes on to the test framework as usual.
  FlutterError.onError = (details) => details.library == 'rendering library'
      ? _caught.add(details)
      : usual?.call(details);
  addTearDown(() => FlutterError.onError = usual);
}

/// What went wrong since the last look, with where; null when nothing did.
String? _problem(WidgetTester tester) {
  if (_caught.isEmpty) return null;
  final words = [
    for (final one in _caught)
      '${one.exceptionAsString().split('\n').first} '
          '${RegExp(r'\w+:file:\S+').firstMatch('$one')?.group(0) ?? ''}',
  ];
  final said = <String>{...words}.join('; ');
  _caught.clear();
  return said;
}

const _pages = ['cooling', 'lights', 'monitor', 'screen', 'report'];

void main() {
  for (final scale in [1.0, 1.5, 2.0]) {
    for (final size in const [Size(1280, 900), Size(760, 700)]) {
      testWidgets('every page at text scale $scale, ${size.width.round()} '
          'wide', (tester) async {
        _collect();
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await start(tester, size: size);
        expect(_problem(tester), isNull, reason: 'at start');
        final wide = size.width >= 900;
        for (final page in _pages) {
          if (!wide) {
            await tester.tap(find.byKey(const ValueKey('sidebar-toggle')));
            await tester.pumpAndSettle();
            expect(_problem(tester), isNull, reason: 'sidebar');
          }
          await go(tester, page);
          expect(_problem(tester), isNull, reason: page);
          if (page == 'report') {
            await tester.tap(find.byKey(const ValueKey('report-read')));
            await tester.pumpAndSettle();
            expect(_problem(tester), isNull, reason: 'report text');
          }
        }
        // The words did grow: a body line is as tall as the scale says.
        final title = tester.getSize(find.text('Hardware report').last);
        expect(title.height, greaterThan(20 * scale));
        await finish(tester);
      });
    }

    testWidgets('settings and search at text scale $scale', (tester) async {
      _collect();
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await start(tester);
      await tester.tap(find.byKey(const ValueKey('side-settings')));
      await tester.pumpAndSettle();
      expect(_problem(tester), isNull, reason: 'settings');
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('side-search')));
      await tester.pumpAndSettle();
      expect(_problem(tester), isNull, reason: 'search');
      await finish(tester);
    });

    testWidgets('the desktop widget at text scale $scale', (tester) async {
      _collect();
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      tester.view.physicalSize = const Size(300, 176);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        DeskWidgetApp(settings: AppSettings.memory(), backend: SimBackend()),
      );
      await tester.pump(const Duration(seconds: 5));
      expect(_problem(tester), isNull);
      expect(find.text('Temperature'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 3));
    });
  }
}
