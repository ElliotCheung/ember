// Getting about: the pages from the keyboard, and a page that is as it was
// left when it is come back to.
import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

Future<void> _ctrl(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pumpAndSettle();
}

bool _selected(WidgetTester tester, String page) =>
    (tester.widget(find.byKey(ValueKey('side-$page'))) as dynamic).selected
        as bool;

void main() {
  testWidgets('Ctrl+1 to Ctrl+5 go to the pages, and search says so', (
    tester,
  ) async {
    await start(tester);
    expect(_selected(tester, 'cooling'), isTrue);
    const pages = ['cooling', 'lights', 'monitor', 'screen', 'report'];
    const keys = [
      LogicalKeyboardKey.digit1,
      LogicalKeyboardKey.digit2,
      LogicalKeyboardKey.digit3,
      LogicalKeyboardKey.digit4,
      LogicalKeyboardKey.digit5,
    ];
    for (final i in [1, 2, 3, 4, 0]) {
      await _ctrl(tester, keys[i]);
      for (final page in pages) {
        expect(_selected(tester, page), page == pages[i], reason: page);
      }
    }

    await _ctrl(tester, LogicalKeyboardKey.keyK);
    for (var i = 1; i <= 5; i++) {
      expect(find.text('Ctrl $i'), findsOneWidget);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await finish(tester);
  });

  testWidgets('lights: the picked light and its look are still picked after '
      'a visit to another page', (tester) async {
    await start(tester, size: const Size(1280, 1100));
    await go(tester, 'lights');
    await tester.tap(find.byKey(const ValueKey('case-zone-2')));
    await tester.pumpAndSettle();
    final picked = tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data)
        .toList();

    await go(tester, 'monitor');
    await go(tester, 'lights');
    final back = tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data)
        .toList();
    expect(back, picked);
    await finish(tester);
  });

  testWidgets('report: the report that was read is still there on return', (
    tester,
  ) async {
    await start(tester);
    await go(tester, 'report');
    await tester.tap(find.byKey(const ValueKey('report-read')));
    await tester.pumpAndSettle();
    final text = tester
        .widget<SelectableText>(find.byKey(const ValueKey('report-text')))
        .data;
    expect(text, contains('hardware report'));

    await go(tester, 'cooling');
    await go(tester, 'report');
    expect(
      tester
          .widget<SelectableText>(find.byKey(const ValueKey('report-text')))
          .data,
      text,
    );
    expect(find.text('Read again'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('a page is scrolled as far as it was left', (tester) async {
    await start(tester, size: const Size(1000, 500));
    final page = find.byWidgetPredicate(
      (w) => w is SingleChildScrollView && w.key is PageStorageKey,
    );
    double offset() => tester
        .state<ScrollableState>(
          find.descendant(of: page, matching: find.byType(Scrollable)).first,
        )
        .position
        .pixels;
    await tester.drag(page, const Offset(0, -240));
    await tester.pumpAndSettle();
    final left = offset();
    expect(left, greaterThan(100));

    await go(tester, 'monitor');
    expect(offset(), 0, reason: 'each page has its own place');
    await go(tester, 'cooling');
    expect(offset(), left);
    await finish(tester);
  });
}
