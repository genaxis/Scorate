import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'library.dart';
import 'share_card.dart';
import 'preferences.dart';

enum _StatsView { library, activity, recap }

class StatisticsPage extends StatefulWidget {
  const StatisticsPage(this.library, this.items, this.prefs, {super.key});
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

  Widget heading(String title) =>
      Text(title, style: Theme.of(context).textTheme.titleLarge);

  Widget panel(String title, List<Widget> children) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(6),
      border: Border.all(color: scheme.outlineVariant),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [heading(title), ...children],
    ),
  );

  Widget metric(String name, String value, {Color? color}) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        value,
        style: Theme.of(context).textTheme.headlineSmall?.copyWith(
          color: color,
          fontWeight: FontWeight.w700,
        ),
      ),
      Text(name, style: TextStyle(color: context.muted)),
    ],
  );

  Widget bar(
    String title,
    int count,
    int total, {
    Color? color,
    String? suffix,
  }) {
    return LayoutBuilder(
      builder: (context, layout) => Row(
        spacing: 8,
        children: [
          SizedBox(
            width: (layout.maxWidth * .42).clamp(0, 205),
            child: Tooltip(
              message: title,
              child: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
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
        ],
      ),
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
    String empty,
  ) {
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
        : [for (final row in rows.take(8)) bar(row.$1, row.$2, total)];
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
    return [
      panel(t('Библиотека сейчас', 'Library overview'), [
        Wrap(
          spacing: 20,
          runSpacing: 8,
          children: [
            metric(t('Всего записей', 'Total entries'), '${items.length}'),
            metric(t('Оценено', 'Rated'), '${scores.length}'),
            metric(t('Завершено', 'Completed'), '${states[2]}'),
            metric(
              t('Средняя оценка', 'Average rating'),
              average?.toStringAsFixed(1) ?? '—',
              color: average == null ? null : prefs.score(context, average),
            ),
          ],
        ),
      ]),
      if (items.isEmpty)
        panel(t('Пока нет данных', 'No library data yet'), [
          Text(
            t(
              'Добавь записи, чтобы увидеть статистику библиотеки.',
              'Add entries to see your library statistics.',
            ),
          ),
        ])
      else ...[
        panel(t('Распределение оценок', 'Rating distribution'), [
          for (int i = 0; i < counts.length; i++)
            bar(
              prefs.ratingLabel(i),
              counts[i],
              scores.length,
              color: prefs.shade(context, i),
            ),
        ]),
        panel(t('Категории', 'Categories'), [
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
        panel(t('Статусы', 'Statuses'), [
          for (int i = 0; i < states.length; i++)
            bar(context.states[i], states[i], items.length),
        ]),
        panel(
          t('Жанры', 'Genres'),
          ranking(
            items,
            (item) => labels(item.genres),
            t('У записей пока нет жанров.', 'Your entries have no genres yet.'),
          ),
        ),
        panel(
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
    return bar(context.types[category], items.length, total, suffix: average);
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
    return panel(context.tr('Календарь активности', 'Activity calendar'), [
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
      if (selectedDay case final day?)
        Text(
          [
            local.formatMediumDate(DateTime(month.year, month.month, day)),
            for (final kind in ActivityKind.values)
              '${kindLabel(kind)}: ${selected.where((event) => event.kind == kind).length}',
          ].join(' · '),
        ),
      Text(
        context.tr(
          'Более насыщенный цвет означает больше действий. Нажми день, чтобы увидеть детали.',
          'A stronger colour means more activity. Select a day to see the breakdown.',
        ),
        style: TextStyle(color: context.muted),
      ),
    ]);
  }

  Widget yearChart(List<LibraryActivity> events) {
    final counts = List.filled(12, 0);
    for (final event in events) {
      counts[event.time.month - 1]++;
    }
    final busiest = counts.reduce((a, b) => a > b ? a : b);
    return panel(context.tr('Активность по месяцам', 'Activity by month'), [
      for (int i = 0; i < 12; i++)
        bar(
          MaterialLocalizations.of(
            context,
          ).formatMonthYear(DateTime(month.year, i + 1)),
          counts[i],
          busiest,
        ),
    ]);
  }

  List<Widget> activityCharts(List<LibraryActivity> events) => [
    yearly ? yearChart(events) : calendar(events),
    panel(context.tr('Что учитывается', 'About this data'), [
      Text(
        context.tr(
          'Добавления, выставленные оценки, изменения прогресса и переходы в «Завершено». Для старых записей даты добавления приблизительные. Прогресс и завершения записываются с версии 0.13.0.',
          'Includes additions, ratings given, progress updates and transitions to Completed. Dates for older additions are approximate. Progress and completions are recorded starting with version 0.13.0.',
        ),
      ),
    ]),
  ];

  Widget recap(List<LibraryActivity> events) {
    final t = context.tr;
    final unique = {for (final kind in ActivityKind.values) kind: <String>{}};
    final ratings = <String, double>{};
    var progressUpdates = 0;
    for (final event in events) {
      unique[event.kind]!.add(event.entryId);
      if (event.score case final score?) ratings[event.entryId] = score;
      if (event.kind == ActivityKind.progress) progressUpdates++;
    }
    final average = ratings.isEmpty
        ? '—'
        : (ratings.values.reduce((a, b) => a + b) / ratings.length)
              .toStringAsFixed(1);
    final lines = [
      (kindLabel(ActivityKind.added), '${unique[ActivityKind.added]!.length}'),
      (kindLabel(ActivityKind.rated), '${ratings.length}'),
      (
        kindLabel(ActivityKind.completed),
        '${unique[ActivityKind.completed]!.length}',
      ),
      (kindLabel(ActivityKind.progress), '$progressUpdates'),
      (t('Средняя оценка за период', 'Average rating for the period'), average),
    ];
    final title = t('Мои итоги · $period', 'My recap · $period');
    return panel(title, [
      Wrap(
        spacing: 20,
        runSpacing: 12,
        children: [for (final line in lines) metric(line.$1, line.$2)],
      ),
      Text(
        t(
          'Средняя — по последней оценке каждой записи за период. Прогресс и завершения учитываются с версии 0.13.0.',
          'The average uses the last rating of each entry within this period. Progress and completions are tracked from version 0.13.0.',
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
    final events = view == _StatsView.library
        ? const <LibraryActivity>[]
        : widget.library.activity(start, end);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: SegmentedButton<_StatsView>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(
                value: _StatsView.library,
                label: Text(t('Библиотека', 'Library')),
              ),
              ButtonSegment(
                value: _StatsView.activity,
                label: Text(t('Активность', 'Activity')),
              ),
              ButtonSegment(
                value: _StatsView.recap,
                label: Text(t('Итоги', 'Recap')),
              ),
            ],
            selected: {view},
            onSelectionChanged: (next) => setState(() => view = next.single),
          ),
        ),
        if (view != _StatsView.library) periodControls(),
        Expanded(
          child: ListView(
            key: ValueKey(view),
            padding: const EdgeInsets.only(bottom: 12),
            children: switch (view) {
              _StatsView.library => libraryCharts(),
              _StatsView.activity => activityCharts(events),
              _StatsView.recap => [recap(events)],
            },
          ),
        ),
      ],
    );
  }
}
