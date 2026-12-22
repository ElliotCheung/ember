// What the tests of the whole app share: starting it against a pretend NUC,
// pressing, going to a page, and taking it down again.
import 'package:ember/app.dart';
import 'package:ember/app_settings.dart';
import 'package:ember/hw/sim.dart';
import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter_test/flutter_test.dart';

/// Starts the whole app against a pretend NUC, in a window of [size].
Future<SimHw> start(
  WidgetTester tester, {
  SimHw? hw,
  Size size = const Size(1280, 900),
  String? startupProblem,
  AppSettings? settings,
  SimBackend? backend,
  bool settle = true,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  // The case picture moves for as long as a light breathes, so the tests
  // ask for a still one, as Windows can.
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  final sim = backend?.hw ?? hw ?? SimHw();
  await tester.pumpWidget(
    EmberApp(
      settings: settings ?? AppSettings.memory(),
      backend: backend ?? SimBackend(sim),
      startupProblem: startupProblem,
    ),
  );
  // A page that is still reading shows a ring that never settles.
  settle ? await tester.pumpAndSettle() : await tester.pump();
  return sim;
}

/// Lets toasts run out and takes the app down, so no timer outlives a test.
Future<void> finish(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 13));
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
}

/// Scrolls to the control with [key], then clicks it.
Future<void> press(WidgetTester tester, String key) async {
  final target = find.byKey(ValueKey(key));
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> go(WidgetTester tester, String page) async {
  await tester.tap(find.byKey(ValueKey('side-$page')));
  await tester.pumpAndSettle();
}
