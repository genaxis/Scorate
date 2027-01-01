import 'dart:math';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'library.dart';
import 'appearance.dart';
import 'collection_store.dart';
import 'preferences.dart';
import 'progress.dart';
import 'goals.dart';
import 'watch_queue.dart';
import 'release_calendar.dart';
import 'entry_indicators.dart';

class Dashboard extends StatefulWidget {
  const Dashboard({
    super.key,
    required this.items,
    required this.ratingDates,
    required this.prefs,
    required this.cover,
    required this.onOpen,
    required this.onDiscover,
    required this.onContinue,
    required this.onRecommend,
    required this.collections,
    required this.onCollection,
    required this.onComplete,
    required this.onQueue,
    required this.onCalendar,
    this.onProgress,
  });

  final List<Entry> items;
  final Map<String, int> ratingDates;
  final Preferences prefs;
  final CollectionStore collections;
  final ValueChanged<int> onCollection;
  final VoidCallback onCalendar;
  final ValueChanged<Entry> onComplete;
  final void Function([List<Entry>? source]) onQueue;
  final Uint8List? Function(String) cover;
  final ValueChanged<Entry> onOpen;
  final void Function(Entry, Tracking, {bool restart})? onProgress;
  final VoidCallback onDiscover, onContinue, onRecommend;

  @override
  State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard> {
  final random = Random();
  String? pickedId;
  GoalProgress? _progress;

  @override
  void didUpdateWidget(Dashboard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.items, oldWidget.items) ||
        !DateUtils.isSameDay(_progress?.now, DateTime.now())) {
      _progress = null;
    }
  }

  void pick(List<Entry> planned) {
    final alternatives = planned
        .where((entry) => entry.id != pickedId)
        .toList();
    final choices = alternatives.isEmpty ? planned : alternatives;
    setState(() => pickedId = choices[random.nextInt(choices.length)].id);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tr;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final items = widget.items;
    final prefs = widget.prefs;
    final local = MaterialLocalizations.of(context);
    final scores = items.map((item) => item.score).whereType<double>().toList();
    final average = scores.isEmpty
        ? '—'
        : (scores.reduce((a, b) => a + b) / scores.length).toStringAsFixed(1);
    final thumbs = <String, Uint8List?>{};

    Widget panel(Widget child, {bool highlight = false}) =>
        SectionCard(highlight: highlight, child: child);

    Widget metric(IconData icon, String name, String value, {Color? color}) =>
        Row(
          spacing: 10,
          children: [
            if (MediaQuery.sizeOf(context).width >= 580)
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: (color ?? scheme.primary).withValues(alpha: .09),
                  borderRadius: controlRadius,
                ),
                child: Icon(icon, size: 19, color: color ?? scheme.primary),
              ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    value,
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: color,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    name,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: context.muted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        );

    Widget entryRow(Entry entry, String? detail, {bool showProgress = false}) {
      final thumbnail = thumbs.putIfAbsent(
        entry.id,
        () => widget.cover(entry.id),
      );
      final score = entry.score;
      final placeholder = Icon(
        categoryIcon(entry.category),
        size: showProgress ? 26 : 19,
        color: scheme.primary,
      );
      final info =
          detail ??
          [
            context.types[entry.category],
            if (entry.year.isNotEmpty) entry.year,
          ].join(' · ');
      return Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: controlRadius,
          onTap: () => widget.onOpen(entry),
          hoverColor: scheme.onSurface.withValues(alpha: .045),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 9),
            child: Row(
              spacing: 10,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: SizedBox(
                    width: showProgress ? 72 : 40,
                    height: showProgress ? 108 : 58,
                    child: ColoredBox(
                      color: scheme.primary.withValues(alpha: .09),
                      child: thumbnail == null
                          ? placeholder
                          : Image.memory(
                              thumbnail,
                              fit: prefs.coverFit,
                              cacheWidth: showProgress ? 180 : 112,
                              errorBuilder: (_, _, _) => placeholder,
                            ),
                    ),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      Tooltip(
                        message: entry.title,
                        excludeFromSemantics: true,
                        child: Text(
                          entry.title,
                          style: showProgress
                              ? theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                )
                              : theme.textTheme.titleSmall,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text(
                        info,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: context.muted,
                        ),
                        maxLines: showProgress ? 2 : 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (showProgress && entry.total > 0)
                        EntryProgressBar(entry, height: 6),
                      if (showProgress && widget.onProgress != null)
                        QuickProgress(
                          entry: entry,
                          compact: true,
                          onComplete: () => widget.onComplete(entry),
                          onChanged: (value, {restart = false}) =>
                              widget.onProgress!(
                                entry,
                                value,
                                restart: restart,
                              ),
                        ),
                    ],
                  ),
                ),
                if (score != null) PersonalRating(score, prefs),
                if (!showProgress)
                  Icon(Icons.chevron_right, size: 17, color: context.muted),
              ],
            ),
          ),
        ),
      );
    }

    Widget heading(DashboardSection section, int count, {String? title}) => Row(
      spacing: 9,
      children: [
        Icon(section.icon, color: scheme.primary, size: 22),
        Expanded(
          child: Text(
            title ?? section.label(context),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: scheme.onSurface.withValues(alpha: .06),
            borderRadius: controlRadius,
          ),
          child: Text(
            '$count',
            style: theme.textTheme.labelMedium?.copyWith(color: context.muted),
          ),
        ),
      ],
    );
    Widget module(
      DashboardSection section,
      List<Entry> entries,
      String empty, {
      String? Function(Entry)? detail,
      VoidCallback? openAll,
      Widget? footer,
      String? title,
      String? openLabel,
    }) => panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          heading(section, entries.length, title: title),
          const SizedBox(height: 8),
          if (entries.isEmpty)
            Text(empty, style: TextStyle(color: context.muted))
          else
            for (
              int i = 0;
              i < min(entries.length, prefs.dashboardLimit);
              i++
            ) ...[
              if (i > 0) const Divider(height: 5, indent: 9, endIndent: 9),
              entryRow(
                entries[i],
                detail?.call(entries[i]),
                showProgress: section == DashboardSection.inProgress,
              ),
            ],
          if (openAll != null &&
              (entries.isNotEmpty || section == DashboardSection.pinned))
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: openAll,
                child: Text(
                  openLabel ?? t('Показать в библиотеке', 'Show in library'),
                ),
              ),
            ),
          if (footer != null) ...[const Divider(height: 16), footer],
        ],
      ),
      highlight: section == DashboardSection.inProgress && entries.isNotEmpty,
    );

    String date(int time) =>
        local.formatShortDate(DateTime.fromMicrosecondsSinceEpoch(time));
    final modules = <DashboardSection, Widget>{};
    if (prefs.showDashboardSection(DashboardSection.thisWeek)) {
      final today = DateUtils.dateOnly(DateTime.now());
      final week = weekEvents(items, today);
      final ordered = [
        ...week.where((e) => !e.day.isBefore(today)),
        ...week.where((e) => e.day.isBefore(today)).toList().reversed,
      ];
      modules[DashboardSection.thisWeek] = panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            heading(DashboardSection.thisWeek, week.length),
            const SizedBox(height: 8),
            if (week.isEmpty)
              Text(
                t(
                  'На эту неделю нет релизов и напоминаний.',
                  'No releases or reminders this week.',
                ),
                style: TextStyle(color: context.muted),
              ),
            for (final event in ordered.take(prefs.dashboardLimit))
              PlanTile(event, widget.onOpen),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: widget.onCalendar,
                child: Text(t('Календарь релизов', 'Release calendar')),
              ),
            ),
          ],
        ),
      );
    }
    late final progress = _progress ??= GoalProgress(
      prefs.library,
      DateTime.now(),
    );
    final showGoals =
        Goal.values.any((g) => g.target(prefs) > 0) &&
        prefs.showDashboardSection(DashboardSection.goals);
    if (showGoals) modules[DashboardSection.goals] = GoalsCard(prefs, progress);
    final pinnedId = prefs.pinnedGroup;
    final pinned = pinnedId == null ? null : widget.collections.find(pinnedId);
    if (pinned != null) {
      modules[DashboardSection.pinned] = module(
        DashboardSection.pinned,
        widget.collections.entriesFor(pinned, items),
        t('В подборке пока нет записей.', 'No entries in this collection yet.'),
        title: pinned.name,
        openAll: () => widget.onCollection(pinned.id),
        openLabel: t('Открыть подборку', 'Open collection'),
      );
    }
    if (prefs.showDashboardSection(DashboardSection.inProgress)) {
      modules[DashboardSection.inProgress] = module(
        DashboardSection.inProgress,
        items.where((item) => item.inProgress).toList(),
        t(
          'Здесь будут записи в процессе и на повторе.',
          'Entries in progress or being revisited will appear here.',
        ),
        detail: (item) => progressLabel(context, item.category, item.tracking),
        openAll: widget.onContinue,
      );
    }
    if (prefs.showDashboardSection(DashboardSection.queue)) {
      final queue = prefs.library.queued(items);
      if (queue.isNotEmpty) {
        final next = queue.first;
        modules[DashboardSection.queue] = module(
          DashboardSection.queue,
          queue,
          '',
          detail: (e) => [
            if (e.id == next.id) t('Далее', 'Next'),
            context.types[e.category],
            if (e.year.isNotEmpty) e.year,
          ].join(' · '),
          footer: Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton.tonalIcon(
                onPressed: () => widget.onOpen(next),
                icon: const Icon(Icons.play_arrow_outlined),
                label: Text(t('Открыть следующую', 'Open next')),
              ),
              TextButton.icon(
                onPressed: () => widget.onQueue(),
                icon: const Icon(Icons.reorder),
                label: Text(t('Изменить очередь', 'Edit queue')),
              ),
            ],
          ),
        );
      }
    }
    final recommend = TextButton.icon(
      onPressed: widget.onRecommend,
      icon: const Icon(Icons.auto_awesome_outlined, size: 18),
      label: Text(t('Что выбрать сегодня?', 'What to pick today?')),
    );
    if (prefs.showDashboardSection(DashboardSection.planned)) {
      final planned = items.where((item) => item.status == 0).toList();
      final picked = planned.where((item) => item.id == pickedId).firstOrNull;
      modules[DashboardSection.planned] = module(
        DashboardSection.planned,
        planned,
        t('Список планов пока пуст.', 'Your plans are empty.'),
        footer: planned.isEmpty
            ? null
            : Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  recommend,
                  TextButton.icon(
                    onPressed: () => widget.onQueue(planned),
                    icon: const Icon(Icons.playlist_add),
                    label: Text(t('Добавить в очередь', 'Add to queue')),
                  ),
                  TextButton.icon(
                    onPressed: () => pick(planned),
                    icon: const Icon(Icons.shuffle, size: 17),
                    label: Text(
                      picked != null && planned.length > 1
                          ? t('Другой вариант', 'Pick another')
                          : t('Выбрать случайно', 'Pick at random'),
                    ),
                  ),
                  if (picked != null)
                    Tooltip(
                      message: t('Открыть запись', 'Open entry'),
                      child: TextButton(
                        onPressed: () => widget.onOpen(picked),
                        child: Text(picked.title),
                      ),
                    ),
                ],
              ),
      );
    }
    if (prefs.showDashboardSection(DashboardSection.recentlyAdded)) {
      final entries = [...items]
        ..sort((a, b) {
          final created = b.created.compareTo(a.created);
          return created == 0 ? b.id.compareTo(a.id) : created;
        });
      modules[DashboardSection.recentlyAdded] = module(
        DashboardSection.recentlyAdded,
        entries,
        t(
          'Добавьте первую запись в библиотеку.',
          'Add your first library entry.',
        ),
        detail: (item) => date(item.created),
      );
    }
    if (prefs.showDashboardSection(DashboardSection.recentlyRated)) {
      final entries =
          items
              .where(
                (item) =>
                    item.score != null &&
                    widget.ratingDates.containsKey(item.id),
              )
              .toList()
            ..sort(
              (a, b) => widget.ratingDates[b.id]!.compareTo(
                widget.ratingDates[a.id]!,
              ),
            );
      modules[DashboardSection.recentlyRated] = module(
        DashboardSection.recentlyRated,
        entries,
        t(
          'Поставь личную оценку, чтобы запись появилась здесь.',
          'Give an entry a personal rating to see it here.',
        ),
        detail: (item) => date(widget.ratingDates[item.id]!),
      );
    }
    if (prefs.showDashboardSection(DashboardSection.favourites)) {
      modules[DashboardSection.favourites] = module(
        DashboardSection.favourites,
        items.where((entry) => entry.favorite).toList(),
        t(
          'Нажмите на сердце на карточке, чтобы добавить её сюда.',
          'Press the heart on a card to add it here.',
        ),
      );
    }

    final metrics = [
      metric(
        Icons.collections_bookmark_outlined,
        t('Всего записей', 'Total entries'),
        '${items.length}',
      ),
      metric(
        Icons.check_circle_outline,
        t('Завершено', 'Completed'),
        '${items.where((item) => item.status == 2).length}',
        color: statusColor(scheme, 2),
      ),
      metric(
        Icons.star_border_rounded,
        t('Оценено', 'Rated'),
        '${scores.length}',
      ),
      metric(
        Icons.insights_outlined,
        t('Средняя оценка', 'Average rating'),
        average,
        color: scheme.primary,
      ),
    ];
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      t('Главная', 'Home'),
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              key: const ValueKey('open-goals'),
              tooltip: t('Настроить цели', 'Edit goals'),
              icon: const Icon(Icons.flag_outlined),
              onPressed: () => showGoalsEditor(context, prefs, progress),
            ),
            const SizedBox(width: 6),
            OutlinedButton.icon(
              onPressed: () => Settings.customizeHome(context, prefs),
              icon: const Icon(Icons.tune, size: 18),
              label: Text(t('Настроить', 'Customize')),
            ),
          ],
        ),
        if (!modules.containsKey(DashboardSection.planned) ||
            !items.any((item) => item.status == 0))
          Align(alignment: AlignmentDirectional.centerStart, child: recommend),
        const SizedBox(height: 12),
        if (items.isEmpty) ...[
          panel(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  t('Библиотека пока пуста', 'Your library is empty'),
                  style: theme.textTheme.titleLarge,
                ),
                Text(
                  t(
                    'Добавьте первую запись, чтобы увидеть сводку.',
                    'Add your first entry to see your overview.',
                  ),
                ),
                TextButton(
                  onPressed: widget.onDiscover,
                  child: Text(t('Найти в каталоге', 'Browse catalogue')),
                ),
              ],
            ),
          ),
          if (showGoals) ...[
            const SizedBox(height: 12),
            modules[DashboardSection.goals]!,
          ],
        ] else ...[
          if (prefs.dashboardSummary) ...[
            panel(
              LayoutBuilder(
                builder: (_, constraints) {
                  final title = Text(
                    t('Сводка библиотеки', 'Library at a glance'),
                    style: theme.textTheme.titleMedium,
                  );
                  final scale = MediaQuery.textScalerOf(context);
                  if (constraints.maxWidth >= scale.scale(900)) {
                    return Row(
                      spacing: 14,
                      children: [
                        Flexible(flex: 3, child: title),
                        const SizedBox(
                          height: 32,
                          child: VerticalDivider(width: 1),
                        ),
                        for (final part in metrics)
                          Expanded(flex: 2, child: part),
                      ],
                    );
                  }
                  final columns = constraints.maxWidth >= scale.scale(660)
                      ? 4
                      : 2;
                  return Column(
                    spacing: 10,
                    children: [
                      Align(alignment: Alignment.centerLeft, child: title),
                      Wrap(
                        runSpacing: 12,
                        children: [
                          for (final part in metrics)
                            SizedBox(
                              width: constraints.maxWidth / columns,
                              child: part,
                            ),
                        ],
                      ),
                    ],
                  );
                },
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (modules.isEmpty)
            Text(
              t(
                'Нажмите «Настроить», чтобы выбрать блоки главной.',
                'Select Customize to choose Home sections.',
              ),
              style: TextStyle(color: context.muted),
            )
          else
            LayoutBuilder(
              builder: (_, constraints) {
                final ordered = [
                  for (final section in prefs.dashboardOrder)
                    if (modules[section] case final part?)
                      KeyedSubtree(key: ValueKey(section), child: part),
                ];
                final wide =
                    constraints.maxWidth >=
                        MediaQuery.textScalerOf(context).scale(740) &&
                    ordered.length > 1;
                Widget column(int start) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 14,
                  children: [
                    for (int i = start; i < ordered.length; i += wide ? 2 : 1)
                      ordered[i],
                  ],
                );
                if (!wide) return column(0);
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 14,
                  children: [
                    Expanded(child: column(0)),
                    Expanded(child: column(1)),
                  ],
                );
              },
            ),
        ],
      ],
    );
  }
}
