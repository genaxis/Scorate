import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'library.dart';
import 'preferences.dart';

class Dashboard extends StatefulWidget {
  const Dashboard({
    super.key,
    required this.items,
    required this.ratingDates,
    required this.card,
    required this.onOpen,
    required this.onAdd,
    required this.onDiscover,
    required this.onLibrary,
    required this.onContinue,
    required this.onFavourites,
    required this.onStats,
  });

  final List<Entry> items;
  final Map<String, int> ratingDates;
  final Widget Function(Entry) card;
  final ValueChanged<Entry> onOpen;
  final VoidCallback onAdd,
      onDiscover,
      onLibrary,
      onContinue,
      onFavourites,
      onStats;

  @override
  State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard> {
  final random = Random();
  String? pickedId;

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
    final planned = <Entry>[];
    final continuing = <Entry>[];
    final favourites = <Entry>[];
    final rated = <Entry>[];
    var completed = 0;
    var scoreSum = 0.0;
    for (final item in items) {
      switch (item.status) {
        case 0:
          planned.add(item);
        case 1 || 5:
          continuing.add(item);
        case 2:
          completed++;
      }
      if (item.favorite) favourites.add(item);
      if (item.score case final score?) {
        rated.add(item);
        scoreSum += score;
      }
    }
    final average = rated.isEmpty
        ? '—'
        : (scoreSum / rated.length).toStringAsFixed(1);
    final recentlyRated =
        rated
            .where((entry) => widget.ratingDates.containsKey(entry.id))
            .toList()
          ..sort(
            (a, b) =>
                widget.ratingDates[b.id]!.compareTo(widget.ratingDates[a.id]!),
          );
    final recentlyAdded = [...items]
      ..sort((a, b) {
        final byCreation = b.created.compareTo(a.created);
        return byCreation == 0 ? b.id.compareTo(a.id) : byCreation;
      });
    final picked = planned.where((item) => item.id == pickedId).firstOrNull;

    Widget panel(Widget child) => Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(6),
      ),
      child: child,
    );

    Widget metric(String name, String value, {Color? color}) => Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: theme.textTheme.headlineSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(name, style: TextStyle(color: scheme.onSurfaceVariant)),
        ],
      ),
    );

    final metrics = panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            t('Сводка библиотеки', 'Library at a glance'),
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 20,
            runSpacing: 8,
            children: [
              metric(t('Всего записей', 'Total entries'), '${items.length}'),
              metric(t('Завершено', 'Completed'), '$completed'),
              metric(t('В избранном', 'Favourites'), '${favourites.length}'),
              metric(
                t('Средняя оценка', 'Average rating'),
                average,
                color: scheme.primary,
              ),
            ],
          ),
          TextButton(
            onPressed: widget.onStats,
            child: Text(t('Открыть статистику', 'Open statistics')),
          ),
        ],
      ),
    );
    final randomPick = panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Text(
            t('Что выбрать сегодня?', 'What should I pick today?'),
            style: theme.textTheme.titleMedium,
          ),
          if (picked == null)
            Text(
              planned.isEmpty
                  ? t(
                      'Добавь запись со статусом «В планах», чтобы получить вариант.',
                      'Add a planned entry to get a suggestion.',
                    )
                  : t(
                      'Случайная запись из списка «В планах».',
                      'Pick a random entry from your plans.',
                    ),
              style: TextStyle(color: scheme.onSurfaceVariant),
            )
          else
            Text(
              picked.title,
              style: theme.textTheme.titleMedium?.copyWith(
                color: scheme.primary,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              FilledButton.tonalIcon(
                onPressed: planned.isEmpty ? null : () => pick(planned),
                icon: const Icon(Icons.shuffle, size: 18),
                label: Text(
                  picked != null && planned.length > 1
                      ? t('Другой вариант', 'Pick another')
                      : t('Выбрать случайно', 'Pick at random'),
                ),
              ),
              if (picked != null)
                TextButton(
                  onPressed: () => widget.onOpen(picked),
                  child: Text(t('Открыть запись', 'Open entry')),
                ),
            ],
          ),
        ],
      ),
    );
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            Text(
              t('Главная', 'Home'),
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                OutlinedButton(
                  onPressed: widget.onLibrary,
                  child: Text(t('Вся библиотека', 'All entries')),
                ),
                FilledButton.icon(
                  onPressed: widget.onAdd,
                  icon: const Icon(Icons.add, size: 18),
                  label: Text(t('Добавить запись', 'Add entry')),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (items.isEmpty)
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
                    'Добавь фильм, игру или книгу. Здесь появятся твои записи и оценки.',
                    'Add a film, game or book to see your entries and ratings here.',
                  ),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: widget.onDiscover,
                  child: Text(t('Найти в обзоре', 'Browse catalogue')),
                ),
              ],
            ),
          )
        else ...[
          LayoutBuilder(
            builder: (_, constraints) => constraints.maxWidth < 720
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 10,
                    children: [metrics, randomPick],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 10,
                    children: [
                      Expanded(flex: 3, child: metrics),
                      Expanded(flex: 2, child: randomPick),
                    ],
                  ),
          ),
          _Shelf(
            title: t('Продолжить', 'Continue'),
            emptyText: t(
              'Здесь будут записи со статусом «В процессе» или «Повторно».',
              'Entries in progress or being revisited will appear here.',
            ),
            entries: continuing,
            card: widget.card,
            openAll: widget.onContinue,
          ),
          _Shelf(
            title: t('Недавно добавленные', 'Recently added'),
            entries: recentlyAdded,
            card: widget.card,
          ),
          _Shelf(
            title: t('Недавно оценённые', 'Recently rated'),
            emptyText: t(
              'Поставь личную оценку, чтобы запись появилась здесь.',
              'Give an entry a personal rating to see it here.',
            ),
            entries: recentlyRated,
            card: widget.card,
          ),
          _Shelf(
            title: t('Избранное', 'Favourites'),
            emptyText: t(
              'Нажми сердце на карточке, чтобы добавить её сюда.',
              'Press the heart on a card to add it here.',
            ),
            entries: favourites,
            card: widget.card,
            openAll: widget.onFavourites,
          ),
        ],
      ],
    );
  }
}

class _Shelf extends StatefulWidget {
  const _Shelf({
    required this.title,
    this.emptyText,
    required this.entries,
    required this.card,
    this.openAll,
  });

  final String title;
  final String? emptyText;
  final List<Entry> entries;
  final Widget Function(Entry) card;
  final VoidCallback? openAll;

  @override
  State<_Shelf> createState() => _ShelfState();
}

class _ShelfState extends State<_Shelf> {
  final scroll = ScrollController();

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final entries = widget.entries;
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Wrap(
            spacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(widget.title, style: theme.textTheme.titleLarge),
              if (widget.openAll != null && entries.isNotEmpty)
                TextButton(
                  onPressed: widget.openAll,
                  child: Text(
                    context.tr('Показать в библиотеке', 'Show in library'),
                  ),
                ),
            ],
          ),
          if (entries.isEmpty)
            Text(widget.emptyText ?? '', style: TextStyle(color: context.muted))
          else
            LayoutBuilder(
              builder: (_, constraints) {
                final width = (constraints.maxWidth * .44).clamp(128.0, 174.0);
                final count = min(entries.length, 8);
                final overflow =
                    count * width + (count - 1) * 10 > constraints.maxWidth;
                return SizedBox(
                  height: 254,
                  child: Scrollbar(
                    controller: scroll,
                    thumbVisibility: overflow,
                    child: ScrollConfiguration(
                      behavior: ScrollConfiguration.of(
                        context,
                      ).copyWith(scrollbars: false),
                      child: ListView.separated(
                        controller: scroll,
                        primary: false,
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.only(bottom: 9),
                        itemCount: count,
                        separatorBuilder: (_, _) => const SizedBox(width: 10),
                        itemBuilder: (_, i) => SizedBox(
                          width: width,
                          child: widget.card(entries[i]),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}
