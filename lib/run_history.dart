import 'package:material_ui/material_ui.dart';

import 'appearance.dart';
import 'entry_indicators.dart';
import 'entry_runs.dart';
import 'preferences.dart';

class RunHistory extends StatefulWidget {
  const RunHistory(this.runs, this.category, this.prefs, {super.key});
  final List<EntryRun> runs;
  final int category;
  final Preferences prefs;
  @override
  State<RunHistory> createState() => _RunHistoryState();
}

class _RunHistoryState extends State<RunHistory> {
  bool all = false;

  String label(EntryRun run) {
    final t = context.tr;
    if (run.number > 0) {
      return t('Повтор ${run.number}', 'Revisit ${run.number}');
    }
    return switch (widget.category) {
      7 => t('Первое прохождение', 'First playthrough'),
      9 || 10 || 11 || 12 || 13 => t('Первое чтение', 'First read'),
      15 => t('Первое прослушивание', 'First listen'),
      8 || 14 => t('Первое знакомство', 'First time'),
      _ => t('Первый просмотр', 'First watch'),
    };
  }

  Widget details(EntryRun run, {bool compare = false}) {
    final t = context.tr;
    final theme = Theme.of(context);
    final dates = MaterialLocalizations.of(context);
    final start = run.start, finish = run.finish;
    final period = [
      if (start != null) dates.formatShortDate(start),
      if (finish != null)
        dates.formatShortDate(finish)
      else
        context.states[run.status],
    ].join(' → ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: Text(
                compare ? t('Личная оценка', 'Personal rating') : label(run),
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            PersonalRating(
              run.score,
              widget.prefs,
              style: theme.textTheme.titleMedium,
            ),
          ],
        ),
        Text(
          start == null
              ? t('Завершено · $period', 'Finished · $period')
              : period,
          style: theme.textTheme.bodyMedium?.copyWith(color: context.muted),
        ),
        if (run.note != null)
          SelectableText(
            run.note!,
            style: theme.textTheme.bodyLarge?.copyWith(height: 1.4),
          )
        else if (compare)
          Text(
            t('Без заметки', 'No note'),
            style: TextStyle(color: context.muted),
          ),
      ],
    );
  }

  void compare() {
    final t = context.tr;
    final runs = widget.runs;
    var left = runs.first, right = runs.last;
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          Widget side(
            EntryRun value,
            EntryRun other,
            ValueChanged<EntryRun> select,
          ) => SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                if (runs.length == 2)
                  Text(label(value), style: Theme.of(ctx).textTheme.titleMedium)
                else
                  ControlMenu<EntryRun>(
                    fieldWidth: 260,
                    tooltip: t('Прохождение', 'Run'),
                    selected: value,
                    options: [
                      for (final run in runs)
                        if (run != other) (run, label(run)),
                    ],
                    onSelected: (run) => update(() => select(run)),
                  ),
                details(value, compare: true),
              ],
            ),
          );
          final a = side(left, right, (v) => left = v);
          final b = side(right, left, (v) => right = v);
          final delta = left.score == null || right.score == null
              ? null
              : right.score! - left.score!;
          return AlertDialog(
            insetPadding: const EdgeInsets.all(14),
            scrollable: true,
            title: Text(t('Сравнение впечатлений', 'Compare impressions')),
            content: SizedBox(
              width: 760,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 14,
                children: [
                  if (MediaQuery.sizeOf(ctx).width >= 720)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 14,
                      children: [
                        Expanded(child: a),
                        Expanded(child: b),
                      ],
                    )
                  else ...[
                    a,
                    b,
                  ],
                  if (delta != null)
                    Text(
                      '${t("Изменение оценки", "Rating change")}: ${delta > 0 ? "+" : ""}${delta.toStringAsFixed(1)}',
                      style: Theme.of(ctx).textTheme.titleMedium,
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(t('Закрыть', 'Close')),
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tr;
    final runs = widget.runs;
    final visible = all ? runs.reversed : runs.reversed.take(2);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final run in visible) ...[
          if (run != runs.last) const Divider(height: 24),
          details(run),
        ],
        if (runs.length > 1)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Wrap(
              spacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: compare,
                  icon: const Icon(Icons.compare_arrows),
                  label: Text(t('Сравнить впечатления', 'Compare impressions')),
                ),
                if (runs.length > 2)
                  TextButton(
                    onPressed: () => setState(() => all = !all),
                    child: Text(
                      all
                          ? t('Свернуть', 'Collapse')
                          : t(
                              'Показать все (${runs.length})',
                              'Show all (${runs.length})',
                            ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
