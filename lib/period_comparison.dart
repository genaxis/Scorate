part of 'statistics.dart';

// Activity is ordered oldest first. Recap and comparison use the same
// per-entry ratings and distinguish progress actions from unique titles.
class _PeriodSummary {
  _PeriodSummary(List<LibraryActivity> events) {
    final ratings = <String, double>{};
    for (final event in events) {
      all.add(event.entryId);
      unique[event.kind]!.add(event.entryId);
      if (event.score case final value?) ratings[event.entryId] = value;
      if (event.kind == ActivityKind.progress) progress++;
    }
    if (ratings.isNotEmpty) {
      average = double.parse(
        (ratings.values.reduce((a, b) => a + b) / ratings.length)
            .toStringAsFixed(1),
      );
    }
  }
  final all = <String>{};
  final unique = {for (final kind in ActivityKind.values) kind: <String>{}};
  int progress = 0;
  double? average;
  int count(ActivityKind kind) =>
      kind == ActivityKind.progress ? progress : unique[kind]!.length;
}

DateTime _offset(DateTime date, bool annual, int step) => annual
    ? DateTime(date.year + step)
    : DateTime(date.year, date.month + step);

extension _Comparison on _StatisticsPageState {
  (DateTime, DateTime) initialPair(bool annual, DateTime anchor) {
    final now = DateTime.now();
    final last = _offset(anchor.isAfter(now) ? now : anchor, annual, 0);
    final first = _offset(last, annual, -1);
    return first.year < 1900
        ? (DateTime(1900), _offset(DateTime(1900), annual, 1))
        : (first, last);
  }

  List<Widget> comparison() {
    final t = context.tr;
    final local = MaterialLocalizations.of(context);
    final annual = yearly;
    final pair = comparisons.putIfAbsent(
      annual,
      () => initialPair(annual, month),
    );
    final dates = [pair.$1, pair.$2];
    final labels = [
      for (final date in dates)
        annual ? '${date.year}' : local.formatMonthYear(date),
    ];
    final summaries = [
      for (final date in dates)
        _PeriodSummary(widget.library.activity(date, _offset(date, annual, 1))),
    ];
    final colors = [scheme.tertiary, scheme.primary];
    final theme = Theme.of(context);
    Future<void> pick(int index) async {
      final selected = await showDialog<DateTime>(
        context: context,
        builder: (_) => _PeriodPicker(dates[index], annual),
      );
      if (selected == null || !mounted) return;
      if (selected == dates[1 - index]) {
        updateComparison(annual, (pair.$2, pair.$1));
      } else {
        updateComparison(
          annual,
          index == 0 ? (selected, pair.$2) : (pair.$1, selected),
        );
      }
    }

    Widget selector(int index) => OutlinedButton(
      key: ValueKey('period-$index'),
      onPressed: () => pick(index),
      style: OutlinedButton.styleFrom(
        foregroundColor: colors[index],
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Flexible(child: Text(labels[index], textAlign: TextAlign.center)),
          const Icon(Icons.arrow_drop_down),
        ],
      ),
    );
    Widget row(
      String id,
      String name,
      ActivityKind? kind,
      List<num?> values, {
      bool score = false,
    }) {
      final a = values.first, b = values.last;
      final change = a == null || b == null ? null : b - a;
      final digits = score ? 1 : 0;
      final diff = change == null
          ? '—'
          : '${change > 0 ? '+' : ''}${change.toStringAsFixed(digits)}';
      final max = score ? 10 : ([a!, b!].reduce((x, y) => x > y ? x : y));
      Widget cell(int i) {
        final value = values[i];
        final enabled = value != null && (score || value > 0);
        final text = value?.toStringAsFixed(digits) ?? '—';
        return Expanded(
          child: Semantics(
            label: '$name · ${labels[i]}',
            child: InkWell(
              key: ValueKey('compare-$id-$i'),
              borderRadius: BorderRadius.circular(8),
              onTap: enabled
                  ? () => results(
                      name,
                      kind: kind,
                      from: dates[i],
                      until: _offset(dates[i], annual, 1),
                      periodLabel: labels[i],
                    )
                  : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            text,
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: enabled ? colors[i] : context.muted,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        if (enabled)
                          Icon(
                            Icons.chevron_right,
                            size: 18,
                            color: context.muted,
                          ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    LinearProgressIndicator(
                      value: value == null || max == 0 ? 0 : value / max,
                      color: colors[i],
                      backgroundColor: scheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(4),
                      minHeight: 6,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }

      return Column(
        children: [
          Row(
            children: [
              Expanded(child: Text(name, style: theme.textTheme.titleSmall)),
              const SizedBox(width: 8),
              Text(
                diff,
                key: ValueKey('delta-$id'),
                style: theme.textTheme.titleSmall?.copyWith(
                  color: change == null || change == 0
                      ? context.muted
                      : scheme.onSurface,
                ),
              ),
            ],
          ),
          Row(children: [cell(0), const SizedBox(width: 24), cell(1)]),
        ],
      );
    }

    final empty = summaries.every((s) => s.all.isEmpty);
    return [
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: [
            ButtonSegment(value: false, label: Text(t('Месяц', 'Month'))),
            ButtonSegment(value: true, label: Text(t('Год', 'Year'))),
          ],
          selected: {annual},
          onSelectionChanged: (v) {
            final size = v.single;
            updateComparison(
              size,
              comparisons[size] ?? initialPair(size, size ? pair.$2 : month),
            );
          },
        ),
      ),
      const SizedBox(height: 12),
      panel(Icons.compare_arrows, t('Сравнение периодов', 'Period comparison'), [
        Row(
          children: [
            Expanded(child: selector(0)),
            IconButton(
              tooltip: t('Поменять местами', 'Swap periods'),
              onPressed: () => updateComparison(annual, (pair.$2, pair.$1)),
              icon: const Icon(Icons.swap_horiz),
            ),
            Expanded(child: selector(1)),
          ],
        ),
        Text(
          t(
            'Изменение справа — второй период минус первый. Нажмите на число, чтобы открыть произведения.',
            'Change on the right is the second period minus the first. Select a value to see entries.',
          ),
          style: theme.textTheme.bodySmall?.copyWith(color: context.muted),
        ),
        if (empty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              t(
                'За оба периода нет действий. Выберите другие даты.',
                'No activity in either period. Choose other dates.',
              ),
            ),
          )
        else ...[
          row('all', t('Всего произведений', 'Total entries'), null, [
            for (final s in summaries) s.all.length,
          ]),
          for (final kind in [
            ActivityKind.added,
            ActivityKind.rated,
            ActivityKind.completed,
            ActivityKind.progress,
          ])
            row(kind.name, kindLabel(kind), kind, [
              for (final s in summaries) s.count(kind),
            ]),
          row(
            'average',
            t('Средняя оценка', 'Average rating'),
            ActivityKind.rated,
            [for (final s in summaries) s.average],
            score: true,
          ),
          Text(
            t(
              'Каждое произведение учитывается один раз в каждом показателе, кроме обновлений прогресса. Для средней берётся последняя оценка за период.',
              'Each metric counts distinct entries except progress updates. The average uses each entry’s last rating in the period.',
            ),
            style: theme.textTheme.bodySmall?.copyWith(color: context.muted),
          ),
        ],
      ]),
    ];
  }
}

class _PeriodPicker extends StatefulWidget {
  const _PeriodPicker(this.date, this.annual);
  final DateTime date;
  final bool annual;
  @override
  State<_PeriodPicker> createState() => _PeriodPickerState();
}

class _PeriodPickerState extends State<_PeriodPicker> {
  late int year = widget.date.year;
  late bool years = widget.annual;
  @override
  Widget build(BuildContext context) {
    final t = context.tr;
    final now = DateTime.now();
    return AlertDialog(
      insetPadding: const EdgeInsets.all(14),
      title: Text(
        years
            ? t('Выберите год', 'Choose year')
            : t('Выберите месяц', 'Choose month'),
      ),
      content: SizedBox(
        width: 340,
        height: 300,
        child: years
            ? YearPicker(
                firstDate: DateTime(1900),
                lastDate: now,
                selectedDate: DateTime(year),
                onChanged: (date) {
                  if (widget.annual) {
                    Navigator.pop(context, DateTime(date.year));
                  } else {
                    setState(() {
                      year = date.year;
                      years = false;
                    });
                  }
                },
              )
            : Column(
                children: [
                  Row(
                    children: [
                      IconButton(
                        tooltip: t('Предыдущий год', 'Previous year'),
                        onPressed: year > 1900
                            ? () => setState(() => year--)
                            : null,
                        icon: const Icon(Icons.chevron_left),
                      ),
                      Expanded(
                        child: TextButton(
                          onPressed: () => setState(() => years = true),
                          child: Text('$year'),
                        ),
                      ),
                      IconButton(
                        tooltip: t('Следующий год', 'Next year'),
                        onPressed: year < now.year
                            ? () => setState(() => year++)
                            : null,
                        icon: const Icon(Icons.chevron_right),
                      ),
                    ],
                  ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: year == now.year ? now.month : 12,
                      itemBuilder: (_, index) {
                        final date = DateTime(year, index + 1);
                        return ListTile(
                          selected: date == widget.date,
                          title: Text(
                            MaterialLocalizations.of(
                              context,
                            ).formatMonthYear(date),
                          ),
                          onTap: () => Navigator.pop(context, date),
                        );
                      },
                    ),
                  ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(t('Отмена', 'Cancel')),
        ),
      ],
    );
  }
}
