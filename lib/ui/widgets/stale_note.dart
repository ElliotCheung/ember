import 'package:fluent_ui/fluent_ui.dart';

import '../../hub.dart';
import '../theme.dart';
import 'common.dart';

/// Says how old the numbers on a page are while readings are being missed,
/// and nothing while they arrive. A number that has stopped moving looks
/// the same as one that is steady, so the page has to say which it is.
class StaleNote extends StatelessWidget {
  final Hub hub;
  const StaleNote(this.hub, {super.key});

  /// "8 seconds", "2 minutes": as exact as a glance needs.
  static String span(int seconds) => seconds < 90
      ? '$seconds seconds'
      : seconds < 5400
      ? '${(seconds / 60).round()} minutes'
      : '${(seconds / 3600).round()} hours';

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int?>(
    valueListenable: hub.staleSeconds,
    builder: (context, seconds, _) => seconds == null
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Notice(
              key: const ValueKey('stale-note'),
              title: Text(
                hub.lastReadAt == null
                    ? 'Ember has not been able to read this computer for '
                          '${span(seconds)}. It keeps trying.'
                    : 'These numbers were read ${span(seconds)} ago. Ember '
                          'could not read this computer since, and keeps '
                          'trying.',
              ),
              icon: AppIcons.warning,
              tone: ChipTone.warn,
            ),
          ),
  );
}
