import 'package:fluent_ui/fluent_ui.dart';

import '../hub.dart';
import 'theme.dart';
import 'widgets/common.dart';

enum _Close { release, hold }

/// Whether the window may close now. While a fan level is held that is the
/// person's to say, because with the window goes the only thing that
/// watches the temperature. When the fans cannot be handed back the window
/// stays, and says so.
Future<bool> mayClose(BuildContext context, Hub hub) async {
  // A level that is being taken this moment: see what comes of it first.
  if (!hub.fansHeld) await hub.settled();
  if (!hub.fansHeld) return true;
  if (!context.mounted) return false;
  final level = hub.cooling?.fanLevel;
  final choice = await showDialog<_Close>(
    context: context,
    builder: (context) => PaperDialog(
      key: const ValueKey('close-question'),
      title: const Text('Close Ember while the fans are held?'),
      content: Text(
        '${level == null ? 'A fan is held at a fixed level' : 'The fans are held at $level %'}. '
        'With Ember closed nothing watches the temperature, and the fans do '
        'not speed up when the NUC gets hot.',
      ),
      actions: [
        Button(
          key: const ValueKey('close-cancel'),
          autofocus: true,
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        Button(
          key: const ValueKey('close-hold'),
          onPressed: () => Navigator.pop(context, _Close.hold),
          child: const Text('Close and keep holding'),
        ),
        FilledButton(
          key: const ValueKey('close-release'),
          onPressed: () => Navigator.pop(context, _Close.release),
          child: const Text('Back to automatic, then close'),
        ),
      ],
    ),
    barrierColor: dialogScrim,
  );
  switch (choice) {
    case null:
      return false;
    case _Close.hold:
      return true;
    case _Close.release:
      await hub.settled();
      // Ember may have let go by itself while the question was open.
      if (!hub.fansHeld) return true;
      final problem = await hub.releaseFans();
      if (problem == null) return true;
      if (context.mounted) {
        showLastingProblem(
          context,
          'The fans are still held, so Ember stays open',
          help: problem,
          details: hub.tries.detailsOf(problem),
        );
      }
      return false;
  }
}
