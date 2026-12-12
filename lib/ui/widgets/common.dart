import 'package:fluent_ui/fluent_ui.dart';

import '../theme.dart';
import 'kit.dart';

enum ChipTone { neutral, accent, ok, warn, bad }

/// Pill-shaped status. State is in the words and the icon, not colour alone.
class StatusChip extends StatelessWidget {
  final String label;
  final ChipTone tone;
  final IconData? icon;
  const StatusChip(
    this.label, {
    super.key,
    this.tone = ChipTone.neutral,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (tone) {
      ChipTone.neutral => (context.subtle, context.text2),
      ChipTone.accent => (context.accentSoft, context.accent),
      ChipTone.ok => (context.okSoft, context.ok),
      ChipTone.warn => (context.warnSoft, context.warn),
      ChipTone.bad => (context.badSoft, context.bad),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: fg),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.caption.copyWith(color: fg),
            ),
          ),
        ],
      ),
    );
  }
}

/// A bordered card, used where a group must read as one object.
class Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
  });
  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: BoxDecoration(
      color: context.card,
      border: Border.all(color: context.stroke),
      borderRadius: Metrics.cardRadius,
    ),
    child: child,
  );
}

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
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: context.serif(28)),
                      if (lead != null) ...[
                        const SizedBox(height: 4),
                        Text(lead!, style: context.bodySecondary),
                      ],
                    ],
                  ),
                ),
                for (final action in actions) ...[
                  const SizedBox(width: 8),
                  action,
                ],
              ],
            ),
            const SizedBox(height: 24),
            ...children,
          ],
        ),
      ),
    ),
  );
}

/// A section heading inside a page.
class SectionTitle extends StatelessWidget {
  final String text;
  final String? note;
  const SectionTitle(this.text, {super.key, this.note});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Metrics.groupGap, bottom: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(text, style: context.bodyStrong),
        if (note != null) ...[
          const SizedBox(height: 2),
          Text(note!, style: context.caption),
        ],
      ],
    ),
  );
}

/// A quiet notice in the page: an icon, a sentence, and at most one button.
class Notice extends StatelessWidget {
  final String text;
  final IconData icon;
  final ChipTone tone;
  final Widget? action;
  const Notice(
    this.text, {
    super.key,
    required this.icon,
    this.tone = ChipTone.neutral,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (tone) {
      ChipTone.warn => (context.warnSoft, context.warn),
      ChipTone.bad => (context.badSoft, context.bad),
      ChipTone.ok => (context.okSoft, context.ok),
      ChipTone.accent => (context.accentSoft, context.accent),
      ChipTone.neutral => (context.sunken, context.text2),
    };
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      decoration: BoxDecoration(color: bg, borderRadius: Metrics.cardRadius),
      child: Row(
        children: [
          Icon(icon, size: 16, color: fg),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: context.body)),
          if (action != null) ...[const SizedBox(width: 12), action!],
        ],
      ),
    );
  }
}

/// A choice shown as a card: icon, name, a line about it, and chips for
/// where it stands. The chosen one carries the accent border.
class ChoiceCard extends StatelessWidget {
  final String title, note;
  final IconData? icon;

  /// Shown in place of [icon], for a card that leads with a colour.
  final Widget? leading;
  final bool selected;
  final List<Widget> chips;
  final VoidCallback? onPressed;
  const ChoiceCard({
    super.key,
    required this.title,
    required this.note,
    this.icon,
    this.leading,
    this.selected = false,
    this.chips = const [],
    this.onPressed,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    enabled: onPressed != null,
    child: HoverButton(
      onPressed: onPressed,
      builder: (context, states) => FocusBorder(
        focused: states.isFocused,
        child: Opacity(
          opacity: onPressed == null && !selected ? .55 : 1,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: states.isHovered && onPressed != null
                  ? context.subtle
                  : context.card,
              border: Border.all(
                color: selected ? context.accent : context.stroke,
                width: selected ? 1.5 : 1,
              ),
              borderRadius: Metrics.cardRadius,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    leading ??
                        Icon(
                          icon,
                          size: 18,
                          color: selected ? context.accent : context.text2,
                        ),
                    const SizedBox(width: 8),
                    Expanded(child: Text(title, style: context.bodyStrong)),
                  ],
                ),
                const SizedBox(height: 6),
                Text(note, style: context.caption),
                if (chips.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(spacing: 6, runSpacing: 4, children: chips),
                ],
              ],
            ),
          ),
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
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(value, style: context.serif(26)),
            if (unit != null) ...[
              const SizedBox(width: 4),
              Text(unit!, style: context.bodySecondary),
            ],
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

/// A thin filled bar for a share of a whole.
class Meter extends StatelessWidget {
  final double value;
  final Color? color;
  const Meter(this.value, {super.key, this.color});
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(3),
    child: SizedBox(
      height: 6,
      width: double.infinity,
      child: Stack(
        children: [
          Positioned.fill(child: ColoredBox(color: context.sunken)),
          FractionallySizedBox(
            widthFactor: value.clamp(0.0, 1.0),
            child: ColoredBox(
              color: color ?? context.accent,
              child: const SizedBox.expand(),
            ),
          ),
        ],
      ),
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
      old.values != values || old.line != line || old.max != max;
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
