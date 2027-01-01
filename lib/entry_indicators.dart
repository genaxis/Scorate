import 'package:material_ui/material_ui.dart';

import 'appearance.dart';
import 'library.dart';
import 'preferences.dart';
import 'progress.dart';

String? entryProgress(BuildContext context, Entry item) {
  if (!item.inProgress &&
      item.season == 0 &&
      item.progress == 0 &&
      item.total == 0) {
    return null;
  }
  return progressLabel(context, item.category, item.tracking);
}

class _StarOutline extends CustomPainter {
  const _StarOutline(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24, size.height / 24);
    final path = Path()
      ..moveTo(12, 2)
      ..lineTo(15.1, 8.5)
      ..lineTo(22.3, 9.5)
      ..lineTo(17.1, 14.55)
      ..lineTo(18.35, 21.65)
      ..lineTo(12, 18.3)
      ..lineTo(5.65, 21.65)
      ..lineTo(6.9, 14.55)
      ..lineTo(1.7, 9.5)
      ..lineTo(8.9, 8.5)
      ..close();
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 1.95
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_StarOutline oldDelegate) => oldDelegate.color != color;
}

class PersonalRating extends StatelessWidget {
  const PersonalRating(
    this.score,
    this.prefs, {
    super.key,
    this.style,
    this.onCover = false,
  });
  final double? score;
  final Preferences prefs;
  final TextStyle? style;
  final bool onCover;

  @override
  Widget build(BuildContext context) {
    final value = score;
    final color = value == null
        ? (onCover ? Colors.white70 : context.muted)
        : prefs.score(context, value, onCover: onCover);
    if (value == null) {
      final label = context.tr('Нет оценки', 'Not rated');
      return Tooltip(
        message: label,
        child: Semantics(
          label: label,
          child: CustomPaint(
            size: const Size.square(19),
            painter: _StarOutline(color),
          ),
        ),
      );
    }
    final label = value.toStringAsFixed(1);
    return Text(
      label,
      semanticsLabel:
          '${context.tr("Личная оценка", "Personal rating")}: $label',
      maxLines: 1,
      style: (style ?? const TextStyle()).copyWith(
        color: color,
        fontWeight: FontWeight.w700,
      ),
    );
  }
}

class EntryStatus extends StatelessWidget {
  const EntryStatus(this.status, {super.key, this.style});
  final int status;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final color = statusColor(Theme.of(context).colorScheme, status);
    final label = context.states[status];
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        Icon(Icons.circle, size: 7, color: color),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: (style ?? const TextStyle()).copyWith(
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

class EntryRatings extends StatelessWidget {
  const EntryRatings(this.item, this.prefs, {super.key, this.compact = false});
  final Entry item;
  final Preferences prefs;
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final label = theme.labelMedium?.copyWith(color: context.muted);
    final t = context.tr;
    return Wrap(
      spacing: 24,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t('Личная оценка', 'Personal rating'), style: label),
            Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: item.score == null
                  ? CrossAxisAlignment.center
                  : CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                PersonalRating(
                  item.score,
                  prefs,
                  key: const ValueKey('personal-score'),
                  style: compact ? theme.headlineSmall : theme.headlineMedium,
                ),
                if (item.score != null)
                  Text(' / 10', style: label)
                else
                  Text(t(' Нет оценки', ' Not rated'), style: theme.bodyMedium),
              ],
            ),
          ],
        ),
        if (item.calculated case final value?)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(t('По критериям', 'Weighted rating'), style: label),
              Text(value.toStringAsFixed(1), style: theme.titleLarge),
            ],
          ),
      ],
    );
  }
}

class StatusBadge extends StatelessWidget {
  const StatusBadge(this.status, {super.key, this.menu = false});
  final int status;
  final bool menu;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: statusColor(theme.colorScheme, status).withValues(alpha: .12),
        borderRadius: controlRadius,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: EntryStatus(status, style: theme.textTheme.titleSmall),
          ),
          if (menu) const Icon(Icons.expand_more, size: 18),
        ],
      ),
    );
  }
}

class EntryProgressBar extends StatelessWidget {
  const EntryProgressBar(
    this.item, {
    super.key,
    this.onCover = false,
    this.height = 4,
  });
  final Entry item;
  final bool onCover;
  final double height;

  @override
  Widget build(BuildContext context) => LinearProgressIndicator(
    value: (item.progress / item.total).clamp(0, 1),
    color: context.accent,
    minHeight: height,
    backgroundColor: onCover
        ? const Color(0x9e191b1d)
        : Theme.of(context).colorScheme.outlineVariant,
    borderRadius: onCover ? null : controlRadius,
  );
}
