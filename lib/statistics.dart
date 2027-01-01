import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'library.dart';
import 'appearance.dart';
import 'diary_page.dart';
import 'share_card.dart';
import 'preferences.dart';

part 'period_comparison.dart';

enum _StatsView { library, activity, recap, compare }

class StatisticsPage extends StatefulWidget {
  const StatisticsPage(
    this.library,
    this.items,
    this.prefs, {
    super.key,
    required this.onOpen,
    required this.onCollect,
  });
  final Future<void> Function(Entry) onOpen;
  final Future<void> Function(List<String>) onCollect;
  final Library library;
  final List<Entry> items;
  final Preferences prefs;

  @override
  State<StatisticsPage> createState() => _StatisticsPageState();
}

class _StatisticsPageState extends State<StatisticsPage> {
  _StatsView view = _StatsView.library;
  bool yearly = false;
  DateTime month = DateTime(DateTime.now().year, DateTime.now().month);
  int? selectedDay;
  final comparisons = <bool, (DateTime, DateTime)>{};

  void updateComparison(bool annual, (DateTime, DateTime) pair) => setState(() {
    yearly = annual;
    selectedDay = null;
    comparisons[annual] = pair;
  });

  ColorScheme get scheme => Theme.of(context).colorScheme;
  DateTime get start => yearly ? DateTime(month.year) : month;
  DateTime get end =>
      yearly ? DateTime(month.year + 1) : DateTime(month.year, month.month + 1);
  String get period => yearly
      ? '${month.year}'
      : MaterialLocalizations.of(context).formatMonthYear(month);

  void shiftPeriod(int step) => setState(() {
    final next = yearly
        ? DateTime(month.year + step, month.month)
        : DateTime(month.year, month.month + step);
    final now = DateTime.now();
    final current = DateTime(now.year, now.month);
    month = next.isAfter(current) ? current : next;
    selectedDay = null;
  });

  String kindLabel(ActivityKind kind) => switch (kind) {
    ActivityKind.added => context.tr('Добавлено', 'Added'),
    ActivityKind.rated => context.tr('Оценено', 'Rated'),
    ActivityKind.progress => context.tr(
      'Обновлений прогресса',
      'Progress updates',
    ),
    ActivityKind.completed => context.tr('Завершено', 'Completed'),
  };

  Future<void> openDiary(DateTime from, DateTime until, String label) {
    return Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (route) => StatefulBuilder(
          builder: (context, refresh) => Scaffold(
            appBar: AppBar(
              title: Text('${context.tr('Дневник', 'Diary')} · $label'),
            ),
            body: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: DiaryPage(
                widget.library,
                widget.items,
                (entry) async {
                  await widget.onOpen(entry);
                  if (context.mounted && mounted) refresh(() {});
                },
                start: from,
                end: until,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget diaryButton(
    DateTime from,
    DateTime until,
    String label, {
    VoidCallback? onReturn,
  }) => TextButton.icon(
    icon: const Icon(Icons.menu_book_outlined),
    label: Text(context.tr('Открыть дневник', 'Open diary')),
    onPressed: () async {
      await openDiary(from, until, label);
      if (mounted) onReturn?.call();
    },
  );

  void results(
    String title, {
    bool Function(Entry)? matches,
    ActivityKind? kind,
    DateTime? from,
    DateTime? until,
    String? periodLabel,
  }) {
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => StatefulBuilder(
          builder: (context, refresh) {
            final t = context.tr;
            final dates = MaterialLocalizations.of(context);
            final latest = <String, LibraryActivity>{};
            final counts = <String, int>{};
            final List<Entry> rows;
            if (from != null && until != null) {
              final all = {for (final entry in widget.items) entry.id: entry};
              // Read the same events as the recap, newest first. Historical
              // ratings and completions can differ from an entry's current state.
              for (final event
                  in widget.library.activity(from, until).reversed) {
                if (kind != null && event.kind != kind) continue;
                latest.putIfAbsent(event.entryId, () => event);
                counts[event.entryId] = (counts[event.entryId] ?? 0) + 1;
              }
              rows = [for (final id in latest.keys) ?all[id]];
            } else {
              rows = matches == null
                  ? widget.items
                  : widget.items.where(matches).toList();
            }
            return Scaffold(
              appBar: AppBar(title: Text(title)),
              body: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 920),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          [
                            ?periodLabel,
                            t(
                              'Произведений: ${rows.length}',
                              'Entries: ${rows.length}',
                            ),
                          ].join(' · '),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Wrap(
                          spacing: 8,
                          children: [
                            TextButton.icon(
                              onPressed: rows.isEmpty
                                  ? null
                                  : () => widget.onCollect(
                                      rows.map((e) => e.id).toList(),
                                    ),
                              icon: const Icon(Icons.playlist_add),
                              label: Text(
                                t('Добавить в подборку', 'Add to collection'),
                              ),
                            ),
                            if (from != null &&
                                until != null &&
                                periodLabel != null)
                              diaryButton(
                                from,
                                until,
                                periodLabel,
                                onReturn: () {
                                  if (context.mounted) refresh(() {});
                                },
                              ),
                          ],
                        ),
                        const Divider(height: 1),
                        Expanded(
                          child: rows.isEmpty
                              ? Center(
                                  child: Text(t('Нет записей', 'No entries')),
                                )
                              : ListView.builder(
                                  itemCount: rows.length,
                                  itemBuilder: (_, index) {
                                    final entry = rows[index];
                                    final event = latest[entry.id];
                                    final count = counts[entry.id] ?? 0;
                                    final rating = event == null
                                        ? entry.score
                                        : event.score;
                                    return ListTile(
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                            vertical: 4,
                                            horizontal: 6,
                                          ),
                                      title: Text(
                                        entry.title,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      subtitle: Text(
                                        [
                                          context.types[entry.category],
                                          if (entry.year.isNotEmpty) entry.year,
                                          if (event == null)
                                            context.states[entry.status]
                                          else ...[
                                            dates.formatShortDate(event.time),
                                            if (kind == ActivityKind.progress)
                                              '${kindLabel(event.kind)}: $count'
                                            else if (kind == null)
                                              t(
                                                'Действий: $count',
                                                'Actions: $count',
                                              ),
                                          ],
                                        ].join(' · '),
                                      ),
                                      trailing: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          if (rating != null &&
                                              (event == null ||
                                                  kind == ActivityKind.rated))
                                            Text(
                                              rating.toStringAsFixed(1),
                                              style: TextStyle(
                                                color: widget.prefs.score(
                                                  context,
                                                  rating,
                                                ),
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                          const Icon(Icons.chevron_right),
                                        ],
                                      ),
                                      onTap: () async {
                                        await widget.onOpen(entry);
                                        if (context.mounted && mounted) {
                                          refresh(() {});
                                        }
                                      },
                                    );
                                  },
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget link(Widget child, VoidCallback? onTap) {
    if (onTap == null) return child;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 4),
          child: child,
        ),
      ),
    );
  }

  Widget panel(
    IconData icon,
    String title,
    List<Widget> children, {
    bool highlight = false,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: SectionCard(
      icon: icon,
      title: title,
      highlight: highlight,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: children,
      ),
    ),
  );

  Widget metric(
    String name,
    String value, {
    Color? color,
    VoidCallback? onTap,
  }) => link(
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
            color: color,
            fontWeight: FontWeight.w700,
          ),
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                name,
                style: TextStyle(
                  color: onTap == null ? context.muted : scheme.primary,
                ),
              ),
            ),
            if (onTap != null)
              Icon(Icons.chevron_right, size: 16, color: scheme.primary),
          ],
        ),
      ],
    ),
    onTap,
  );

  Widget bar(
    String title,
    int count,
    int total, {
    Color? color,
    String? suffix,
    VoidCallback? onTap,
  }) {
    return link(
      LayoutBuilder(
        builder: (context, layout) => Row(
          spacing: 8,
          children: [
            SizedBox(
              width: (layout.maxWidth * .42).clamp(0, 205),
              child: Tooltip(
                message: title,
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            Expanded(
              child: LinearProgressIndicator(
                value: total == 0 ? 0 : count / total,
                minHeight: 7,
                borderRadius: BorderRadius.circular(4),
                backgroundColor: scheme.surfaceContainerHighest,
                color: color ?? scheme.primary,
                semanticsLabel: title,
                semanticsValue: '$count',
              ),
            ),
            Text(
              suffix == null ? '$count' : '$count · $suffix',
              textAlign: TextAlign.end,
            ),
            if (onTap != null)
              Icon(
                Icons.chevron_right,
                size: 16,
                color: count == 0 ? Colors.transparent : scheme.primary,
              ),
          ],
        ),
      ),
      count == 0 ? null : onTap,
    );
  }

  Iterable<String> labels(String value) => value
      .split(RegExp(r'[,;·\n]'))
      .map((text) => text.trim())
      .where((text) => text.isNotEmpty);

  Iterable<String> credits(Entry item, {required bool studio}) sync* {
    for (final section in item.credits.split(RegExp(r'[·;\n]'))) {
      final separator = section.indexOf(':');
      if (separator >= 0) {
        final role = section.substring(0, separator).trim().toLowerCase();
        final roles = studio
            ? const {
                'студия',
                'студии',
                'разработчик',
                'разработчики',
                'издатель',
                'издательство',
                'studio',
                'developer',
                'publisher',
              }
            : const {
                'автор',
                'авторы',
                'режиссёр',
                'режиссер',
                'сценарист',
                'исполнитель',
                'author',
                'director',
                'writer',
                'artist',
              };
        if (roles.contains(role)) {
          yield* labels(section.substring(separator + 1));
        }
      } else if (studio
          ? item.source.startsWith('Steam · ')
          : item.source.startsWith('Open Library · ')) {
        yield* labels(section);
      }
    }
  }

  List<Widget> ranking(
    Iterable<Entry> entries,
    Iterable<String> Function(Entry) names,
    String empty, {
    bool favouritesOnly = false,
  }) {
    final counts = <String, (String, int)>{};
    var total = 0;
    for (final entry in entries) {
      total++;
      final seen = <String>{};
      for (final name in names(entry)) {
        final key = name.toLowerCase();
        if (!seen.add(key)) continue;
        final old = counts[key];
        counts[key] = (old?.$1 ?? name, (old?.$2 ?? 0) + 1);
      }
    }
    final rows = counts.values.toList()
      ..sort((a, b) {
        final frequency = b.$2.compareTo(a.$2);
        return frequency == 0 ? a.$1.compareTo(b.$1) : frequency;
      });
    return rows.isEmpty
        ? [Text(empty, style: TextStyle(color: context.muted))]
        : [
            for (final row in rows.take(8))
              bar(
                row.$1,
                row.$2,
                total,
                onTap: () => results(
                  row.$1,
                  matches: (entry) =>
                      (!favouritesOnly || entry.favorite) &&
                      names(entry).any(
                        (name) => name.toLowerCase() == row.$1.toLowerCase(),
                      ),
                ),
              ),
          ];
  }

  List<Widget> libraryCharts() {
    final t = context.tr;
    final prefs = widget.prefs;
    final items = widget.items;
    final scores = items.map((item) => item.score).whereType<double>().toList();
    final counts = List.filled(prefs.ratingRanges.length, 0);
    final states = List.filled(statuses.length, 0);
    final byCategory = <int, List<Entry>>{};
    for (final score in scores) {
      counts[prefs.ratingIndex(score)]++;
    }
    for (final item in items) {
      states[item.status]++;
      byCategory.putIfAbsent(item.category, () => []).add(item);
    }
    final categoryRows = byCategory.entries.toList()
      ..sort((a, b) => b.value.length.compareTo(a.value.length));
    final average = scores.isEmpty
        ? null
        : scores.reduce((a, b) => a + b) / scores.length;
    final favourites = items.where((entry) => entry.favorite);
    final rated = t('Оценено', 'Rated');
    final completed = t('Завершено', 'Completed');
    final all = t('Всего записей', 'Total entries');
    void showRated() => results(rated, matches: (e) => e.score != null);
    return [
      panel(
        Icons.library_books_outlined,
        t('Библиотека сейчас', 'Library overview'),
        [
          Wrap(
            spacing: 20,
            runSpacing: 8,
            children: [
              metric(
                all,
                '${items.length}',
                onTap: items.isEmpty ? null : () => results(all),
              ),
              metric(
                rated,
                '${scores.length}',
                onTap: scores.isEmpty ? null : showRated,
              ),
              metric(
                completed,
                '${states[2]}',
                onTap: states[2] == 0
                    ? null
                    : () => results(completed, matches: (e) => e.status == 2),
              ),
              metric(
                t('Средняя оценка', 'Average rating'),
                average?.toStringAsFixed(1) ?? '—',
                color: average == null ? null : prefs.score(context, average),
                onTap: average == null ? null : showRated,
              ),
            ],
          ),
        ],
        highlight: true,
      ),
      if (items.isEmpty)
        panel(Icons.info_outline, t('Пока нет данных', 'No library data yet'), [
          Text(
            t(
              'Добавьте записи, чтобы увидеть статистику библиотеки.',
              'Add entries to see your library statistics.',
            ),
          ),
        ])
      else ...[
        panel(
          Icons.star_outline,
          t('Распределение оценок', 'Rating distribution'),
          [
            for (int i = 0; i < counts.length; i++)
              bar(
                prefs.ratingLabel(i),
                counts[i],
                scores.length,
                color: prefs.shade(context, i),
                onTap: () => results(
                  prefs.ratingLabel(i),
                  matches: (e) =>
                      e.score != null && prefs.ratingIndex(e.score!) == i,
                ),
              ),
          ],
        ),
        panel(Icons.grid_view, t('Категории', 'Categories'), [
          Text(
            t(
              'Число записей · средняя личная оценка',
              'Entries · average personal rating',
            ),
            style: TextStyle(color: context.muted),
          ),
          for (final category in categoryRows)
            categoryBar(category.key, category.value, items.length),
        ]),
        panel(Icons.donut_large, t('Статусы', 'Statuses'), [
          for (int i = 0; i < states.length; i++)
            bar(
              context.states[i],
              states[i],
              items.length,
              color: statusColor(scheme, i),
              onTap: () =>
                  results(context.states[i], matches: (e) => e.status == i),
            ),
        ]),
        panel(
          Icons.sell_outlined,
          t('Жанры', 'Genres'),
          ranking(
            items,
            (item) => labels(item.genres),
            t('У записей пока нет жанров.', 'Your entries have no genres yet.'),
          ),
        ),
        panel(
          Icons.favorite_outline,
          t(
            'Авторы и студии из избранного',
            'Creators and studios in favourites',
          ),
          [
            Text(
              t('Авторы', 'Creators'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            ...ranking(
              favourites,
              (item) => credits(item, studio: false),
              t('Нет указанных авторов.', 'No named creators.'),
              favouritesOnly: true,
            ),
            const Divider(),
            Text(
              t('Студии и издатели', 'Studios and publishers'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            ...ranking(
              favourites,
              (item) => credits(item, studio: true),
              t(
                'Нет указанных студий и издателей.',
                'No named studios or publishers.',
              ),
              favouritesOnly: true,
            ),
          ],
        ),
      ],
    ];
  }

  Widget categoryBar(int category, List<Entry> items, int total) {
    final scores = items
        .map((entry) => entry.score)
        .whereType<double>()
        .toList();
    final average = scores.isEmpty
        ? '—'
        : (scores.reduce((a, b) => a + b) / scores.length).toStringAsFixed(1);
    return bar(
      context.types[category],
      items.length,
      total,
      suffix: average,
      onTap: () => results(
        context.types[category],
        matches: (e) => e.category == category,
      ),
    );
  }

  Widget periodControls() {
    final t = context.tr;
    final now = DateTime.now();
    final current = yearly
        ? month.year == now.year
        : month.year == now.year && month.month == now.month;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(value: false, label: Text(t('Месяц', 'Month'))),
              ButtonSegment(value: true, label: Text(t('Год', 'Year'))),
            ],
            selected: {yearly},
            onSelectionChanged: (size) => setState(() {
              yearly = size.single;
              selectedDay = null;
            }),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: t('Предыдущий период', 'Previous period'),
                onPressed: month.year > 1 || (!yearly && month.month > 1)
                    ? () => shiftPeriod(-1)
                    : null,
                icon: const Icon(Icons.chevron_left),
              ),
              Text(period),
              IconButton(
                tooltip: t('Следующий период', 'Next period'),
                onPressed: current ? null : () => shiftPeriod(1),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget calendar(List<LibraryActivity> events) {
    final local = MaterialLocalizations.of(context);
    final weekdays = local.narrowWeekdays;
    final first = local.firstDayOfWeekIndex;
    final blanks = (month.weekday % 7 - first + 7) % 7;
    final length = DateTime(month.year, month.month + 1, 0).day;
    final byDay = <int, List<LibraryActivity>>{};
    for (final event in events) {
      byDay.putIfAbsent(event.time.day, () => []).add(event);
    }
    final selected = byDay[selectedDay] ?? const <LibraryActivity>[];
    final date = DateTime(month.year, month.month, selectedDay ?? 1);
    final nextDay = DateTime(date.year, date.month, date.day + 1);
    final dayLabel = local.formatFullDate(date);
    return panel(
      Icons.calendar_month_outlined,
      context.tr('Календарь активности', 'Activity calendar'),
      [
        Row(
          children: [
            for (int i = 0; i < 7; i++)
              Expanded(
                child: Center(
                  child: Text(
                    weekdays[(first + i) % 7],
                    style: TextStyle(color: context.muted),
                  ),
                ),
              ),
          ],
        ),
        LayoutBuilder(
          builder: (_, layout) => GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              crossAxisSpacing: 4,
              mainAxisSpacing: 4,
              childAspectRatio: layout.maxWidth > 420 ? 2 : 1.15,
            ),
            itemCount: blanks + length,
            itemBuilder: (_, index) {
              final day = index - blanks + 1;
              if (day < 1) return const SizedBox.shrink();
              final count = byDay[day]?.length ?? 0;
              final date = DateTime(month.year, month.month, day);
              return Tooltip(
                message:
                    '${local.formatFullDate(date)} · ${context.tr("Действий", "Actions")}: $count',
                child: OutlinedButton(
                  style: ButtonStyle(
                    padding: const WidgetStatePropertyAll(EdgeInsets.zero),
                    minimumSize: const WidgetStatePropertyAll(Size.zero),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    backgroundColor: WidgetStatePropertyAll(
                      count == 0
                          ? scheme.surfaceContainer
                          : scheme.primary.withValues(
                              alpha: count == 1
                                  ? .13
                                  : count <= 3
                                  ? .23
                                  : .34,
                            ),
                    ),
                    foregroundColor: WidgetStatePropertyAll(scheme.onSurface),
                    side: WidgetStatePropertyAll(
                      BorderSide(
                        color: selectedDay == day
                            ? scheme.primary
                            : scheme.outlineVariant,
                      ),
                    ),
                  ),
                  onPressed: () => setState(() => selectedDay = day),
                  child: Text('$day'),
                ),
              );
            },
          ),
        ),
        if (selectedDay case final day?) ...[
          Text(
            [
              local.formatMediumDate(DateTime(month.year, month.month, day)),
              for (final kind in ActivityKind.values)
                '${kindLabel(kind)}: ${selected.where((event) => event.kind == kind).length}',
            ].join(' · '),
          ),
          Wrap(
            spacing: 8,
            children: [
              if (selected.isNotEmpty)
                TextButton.icon(
                  icon: const Icon(Icons.list_alt),
                  label: Text(
                    context.tr('Произведения за день', 'Entries for this day'),
                  ),
                  onPressed: () => results(
                    context.tr('За день', 'Daily activity'),
                    from: date,
                    until: nextDay,
                    periodLabel: dayLabel,
                  ),
                ),
              diaryButton(date, nextDay, dayLabel),
            ],
          ),
        ],
        Text(
          context.tr(
            'Чем насыщеннее цвет, тем больше действий. Выберите день, чтобы увидеть подробности.',
            'A stronger colour means more activity. Select a day to see the breakdown.',
          ),
          style: TextStyle(color: context.muted),
        ),
      ],
    );
  }

  Widget yearChart(List<LibraryActivity> events) {
    final counts = List.filled(12, 0);
    for (final event in events) {
      counts[event.time.month - 1]++;
    }
    final busiest = counts.reduce((a, b) => a > b ? a : b);
    return panel(
      Icons.bar_chart,
      context.tr('Активность по месяцам', 'Activity by month'),
      [
        for (int i = 0; i < 12; i++)
          bar(
            MaterialLocalizations.of(
              context,
            ).formatMonthYear(DateTime(month.year, i + 1)),
            counts[i],
            busiest,
            onTap: () => setState(() {
              month = DateTime(month.year, i + 1);
              yearly = false;
              selectedDay = null;
              view = _StatsView.recap;
            }),
          ),
      ],
    );
  }

  List<Widget> activityCharts(List<LibraryActivity> events) => [
    yearly ? yearChart(events) : calendar(events),
    panel(Icons.info_outline, context.tr('Что учитывается', 'About this data'), [
      Text(
        context.tr(
          'Добавления, выставленные оценки, изменения прогресса и переходы в «Завершено». Для старых записей даты добавления приблизительные.',
          'Includes additions, ratings given, progress updates and transitions to Completed. Dates for older additions are approximate.',
        ),
      ),
    ]),
  ];

  Widget recap(List<LibraryActivity> events) {
    final t = context.tr;
    final summary = _PeriodSummary(events);
    final metrics = [
      for (final kind in [
        ActivityKind.added,
        ActivityKind.rated,
        ActivityKind.completed,
        ActivityKind.progress,
      ])
        (kind, kindLabel(kind), '${summary.count(kind)}'),
      (
        ActivityKind.rated,
        t('Средняя оценка за период', 'Average rating for the period'),
        summary.average?.toStringAsFixed(1) ?? '—',
      ),
    ];
    final lines = [for (final (_, name, value) in metrics) (name, value)];
    final title = t('Мои итоги · $period', 'My recap · $period');
    return panel(Icons.insights, title, [
      Wrap(
        spacing: 20,
        runSpacing: 12,
        children: [
          for (final (kind, name, value) in metrics)
            metric(
              name,
              value,
              onTap: summary.count(kind) == 0
                  ? null
                  : () => results(
                      name,
                      from: start,
                      until: end,
                      periodLabel: period,
                      kind: kind,
                    ),
            ),
        ],
      ),
      Wrap(
        spacing: 8,
        children: [
          TextButton.icon(
            onPressed: events.isEmpty
                ? null
                : () => results(
                    t('Все за период', 'All entries for period'),
                    from: start,
                    until: end,
                    periodLabel: period,
                  ),
            icon: const Icon(Icons.list_alt),
            label: Text(t('Все за период', 'All entries for period')),
          ),
          diaryButton(start, end, period),
          TextButton.icon(
            onPressed: events.isEmpty
                ? null
                : () => widget.onCollect(
                    events.reversed.map((e) => e.entryId).toSet().toList(),
                  ),
            icon: const Icon(Icons.playlist_add),
            label: Text(t('Все в подборку', 'Collect all')),
          ),
        ],
      ),
      Text(
        t(
          'Средняя — по последней оценке каждой записи за период.',
          'The average uses the last rating of each entry within this period.',
        ),
        style: TextStyle(color: context.muted),
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          onPressed: events.isEmpty
              ? null
              : () async {
                  var message = t('Итоги скопированы', 'Recap copied');
                  try {
                    await Clipboard.setData(
                      ClipboardData(
                        text: [
                          title,
                          for (final line in lines) '${line.$1}: ${line.$2}',
                        ].join('\n'),
                      ),
                    );
                  } on PlatformException {
                    message = t(
                      'Не удалось скопировать итоги',
                      'Could not copy recap',
                    );
                  }
                  if (!mounted) return;
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(SnackBar(content: Text(message)));
                },
          icon: const Icon(Icons.copy_outlined),
          label: Text(t('Скопировать итоги', 'Copy recap')),
        ),
      ),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: OutlinedButton.icon(
          onPressed: events.isEmpty
              ? null
              : () => saveShareCard(
                  context,
                  title: title,
                  subtitle: yearly
                      ? t('Итоги года', 'Year in review')
                      : t('Итоги месяца', 'Month in review'),
                  metrics: lines,
                ),
          icon: const Icon(Icons.download_outlined),
          label: Text(t('Сохранить итоги в PNG', 'Save recap as PNG')),
        ),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tr;
    final events = view == _StatsView.library || view == _StatsView.compare
        ? const <LibraryActivity>[]
        : widget.library.activity(start, end);
    final tabs = {
      _StatsView.library: t('Библиотека', 'Library'),
      _StatsView.activity: t('Активность', 'Activity'),
      _StatsView.recap: t('Итоги', 'Recap'),
      _StatsView.compare: t('Сравнение', 'Compare'),
    };
    void switchView(_StatsView next) => setState(() => view = next);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: LayoutBuilder(
            builder: (_, box) {
              if (box.maxWidth < MediaQuery.textScalerOf(context).scale(480)) {
                return Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final tab in tabs.entries)
                      ChoiceChip(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        labelPadding: const EdgeInsets.symmetric(horizontal: 8),
                        label: Text(tab.value),
                        selected: view == tab.key,
                        showCheckmark: false,
                        onSelected: (_) => switchView(tab.key),
                      ),
                  ],
                );
              }
              return SegmentedButton<_StatsView>(
                showSelectedIcon: false,
                segments: [
                  for (final tab in tabs.entries)
                    ButtonSegment(value: tab.key, label: Text(tab.value)),
                ],
                selected: {view},
                onSelectionChanged: (next) => switchView(next.single),
              );
            },
          ),
        ),
        if (view == _StatsView.activity || view == _StatsView.recap)
          periodControls(),
        Expanded(
          child: ListView(
            key: ValueKey(view),
            padding: const EdgeInsets.only(bottom: 12),
            children: switch (view) {
              _StatsView.library => libraryCharts(),
              _StatsView.activity => activityCharts(events),
              _StatsView.recap => [recap(events)],
              _StatsView.compare => comparison(),
            },
          ),
        ),
      ],
    );
  }
}
