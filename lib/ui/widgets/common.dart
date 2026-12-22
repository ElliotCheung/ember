import 'package:fluent_ui/fluent_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:paper_clay/common.dart';

import '../theme.dart';
import 'kit.dart';

export 'package:paper_clay/common.dart';
export 'package:paper_clay/surfaces.dart';

/// A problem that stays at the bottom of the window until it is closed or
/// the next message takes its place: a change that did not reach the
/// computer, which is not something to miss by looking away for eight
/// seconds. (A slip that needs no answer, such as a colour typed wrongly,
/// is still a `showProblem`, which leaves by itself.)
///
/// paper_clay has `showProblem(stays: true)` for this from 0.5.0; until Ember
/// moves to that tag, this is the same thing built from its `showMessage`.
void showLastingProblem(
  BuildContext context,
  String title, {
  String? help,
  String? details,
}) => showMessage(
  context,
  // No clock of its own: a day is longer than a window stays open.
  duration: const Duration(days: 1),
  builder: (context, close) =>
      PlainError(title: title, help: help, details: details, onClose: close),
);

/// A page: a serif title, one line under it, then its sections, in a
/// centred column that scrolls.
class PageFrame extends StatelessWidget {
  final String title;
  final String? lead;
  final List<Widget> actions;
  final List<Widget> children;
  const PageFrame({
    super.key,
    required this.title,
    this.lead,
    this.actions = const [],
    required this.children,
  });

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    // How far the page was scrolled is kept for when it is come back to.
    key: PageStorageKey<String>('page-$title'),
    padding: const EdgeInsets.fromLTRB(
      Metrics.pageGutter,
      28,
      Metrics.pageGutter,
      40,
    ),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: Metrics.pageMaxWidth),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LayoutBuilder(
              builder: (context, box) {
                final heading = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: context.serif(28)),
                    if (lead != null) ...[
                      const SizedBox(height: 4),
                      Text(lead!, style: context.bodySecondary),
                    ],
                  ],
                );
                // Beside the title while there is room for both. In a
                // narrow window, or with the text set large, under it.
                final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
                if (actions.isEmpty || box.maxWidth >= 620 * scale) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(child: heading),
                      for (final action in actions) ...[
                        const SizedBox(width: 8),
                        action,
                      ],
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    heading,
                    const SizedBox(height: 12),
                    Wrap(spacing: 8, runSpacing: 8, children: actions),
                  ],
                );
              },
            ),
            const SizedBox(height: 24),
            ...children,
          ],
        ),
      ),
    ),
  );
}

/// A number with its name: the unit of the monitor.
class Stat extends StatelessWidget {
  final String label, value;
  final String? unit, note;
  final IconData? icon;
  final Widget? below;
  const Stat({
    super.key,
    required this.label,
    required this.value,
    this.unit,
    this.note,
    this.icon,
    this.below,
  });

  @override
  Widget build(BuildContext context) => Panel(
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (icon != null) ...[
              Icon(icon, size: 14, color: context.text2),
              const SizedBox(width: 6),
            ],
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.caption,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        // Number and unit side by side, and on two lines when the text is
        // set too large for one.
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.end,
          spacing: 4,
          children: [
            Text(value, style: context.serif(26)),
            if (unit != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(unit!, style: context.bodySecondary),
              ),
          ],
        ),
        if (note != null) ...[
          const SizedBox(height: 2),
          Text(
            note!,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: context.caption,
          ),
        ],
        if (below != null) ...[const SizedBox(height: 10), below!],
      ],
    ),
  );
}

/// The recent past of one number, as a line.
class Sparkline extends StatelessWidget {
  final List<double> values;
  final double max;
  const Sparkline(this.values, {super.key, this.max = 100});
  @override
  Widget build(BuildContext context) => SizedBox(
    height: 36,
    child: CustomPaint(
      painter: _SparkPainter(values, max, context.accent, context.accentSoft),
      size: Size.infinite,
    ),
  );
}

class _SparkPainter extends CustomPainter {
  final List<double> values;
  final double max;
  final Color line, fill;
  _SparkPainter(this.values, this.max, this.line, this.fill);

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    const slots = 60;
    final step = size.width / (slots - 1);
    final start = slots - values.length;
    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final x = (start + i) * step;
      final y =
          size.height -
          2 -
          (values[i] / max).clamp(0.0, 1.0) * (size.height - 4);
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    final area = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(start * step, size.height)
      ..close();
    canvas.drawPath(area, Paint()..color = fill);
    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_SparkPainter old) =>
      // By what is in the list: a new list with the same numbers draws the
      // same line, and the same list with a number added does not.
      !listEquals(old.values, values) ||
      old.line != line ||
      old.fill != fill ||
      old.max != max;
}

/// Lays children out in equal columns, as many as fit.
class TileGrid extends StatelessWidget {
  final List<Widget> children;
  final double minWidth;
  const TileGrid({super.key, required this.children, this.minWidth = 220});
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      const gap = 12.0;
      // Larger text needs wider tiles, so fewer of them fit a row.
      final minWidth =
          this.minWidth * MediaQuery.textScalerOf(context).scale(14) / 14;
      final columns = ((box.maxWidth + gap) / (minWidth + gap)).floor().clamp(
        1,
        children.isEmpty ? 1 : children.length,
      );
      // Whole rows, so the tiles of a row share its height.
      return Column(
        children: [
          for (var start = 0; start < children.length; start += columns) ...[
            if (start > 0) const SizedBox(height: gap),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = start; i < start + columns; i++) ...[
                    if (i > start) const SizedBox(width: gap),
                    Expanded(
                      child: i < children.length
                          ? children[i]
                          : const SizedBox.shrink(),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      );
    },
  );
}
