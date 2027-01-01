import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'appearance.dart';
import 'library.dart';
import 'preferences.dart';
import 'rankings_store.dart';

class Duels extends StatefulWidget {
  const Duels(this.store, this.items, this.cover, this.prefs, {super.key});
  final RankingsStore store;
  final List<Entry> items;
  final Uint8List? Function(String) cover;
  final Preferences prefs;

  @override
  State<Duels> createState() => _DuelsState();
}

class _DuelsState extends State<Duels> {
  int category = -1;
  final skipped = <DuelPair>{};
  DuelPair? previous;

  void vote(Entry winner, Entry loser) {
    try {
      if (widget.store.vote(winner.id, loser.id)) {
        setState(() => previous = duelPair(winner.id, loser.id));
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.tr(
                'Произведение больше недоступно',
                'An entry is no longer available',
              ),
            ),
          ),
        );
      }
    } catch (_) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              'Не удалось записать результат',
              'Could not save result',
            ),
          ),
        ),
      );
    }
  }

  Widget candidate(Entry entry, Entry other) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final image = widget.cover(entry.id);
    final placeholder = Icon(
      categoryIcon(entry.category),
      size: 30,
      color: context.muted,
    );
    return OutlinedButton(
      onPressed: () => vote(entry, other),
      style: ButtonStyle(
        shape: const WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: panelRadius),
        ),
        backgroundColor: WidgetStatePropertyAll(scheme.surfaceContainerLow),
        padding: const WidgetStatePropertyAll(EdgeInsets.all(12)),
      ),
      child: Row(
        spacing: 12,
        children: [
          ClipRRect(
            borderRadius: controlRadius,
            child: SizedBox(
              width: 66,
              height: 94,
              child: ColoredBox(
                color: scheme.surfaceContainerHighest,
                child: image == null
                    ? placeholder
                    : Image.memory(
                        image,
                        fit: BoxFit.cover,
                        cacheWidth: 180,
                        errorBuilder: (_, _, _) => placeholder,
                      ),
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 5,
              children: [
                Text(
                  entry.title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  [
                    context.types[entry.category],
                    if (entry.year.isNotEmpty) entry.year,
                  ].join(' · '),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: context.muted,
                  ),
                ),
                if (entry.score case final score?)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 4,
                    children: [
                      Icon(
                        Icons.star_rounded,
                        size: 18,
                        color: widget.prefs.score(context, score),
                      ),
                      Text(
                        score.toStringAsFixed(1),
                        style: TextStyle(
                          color: widget.prefs.score(context, score),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, size: 18),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tr;
    final history = widget.store.duels();
    final byId = {for (final entry in widget.items) entry.id: entry};
    final entries = widget.items
        .where((item) => category < 0 || item.category == category)
        .toList();
    final eligible = entries.where((entry) => entry.score != null).length;
    final pair = history.suggest(entries, skipped, previous: previous);
    final top =
        entries
            .where((entry) => history.standings.containsKey(entry.id))
            .toList()
          ..sort((a, b) {
            final points = history.standings[b.id]!.points.compareTo(
              history.standings[a.id]!.points,
            );
            if (points != 0) return points;
            return (b.score ?? -1).compareTo(a.score ?? -1);
          });

    return ListView(
      padding: const EdgeInsets.only(bottom: 12),
      children: [
        SectionCard(
          highlight: true,
          icon: Icons.compare_arrows,
          title: t('Что понравилось больше?', 'Which did you prefer?'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                t(
                  'Выберите одно из двух произведений. У дуэлей отдельный рейтинг, личные оценки сохраняются.',
                  'Compare rated entries. Duels build a separate ranking and do not change your personal ratings.',
                ),
                style: TextStyle(color: context.muted),
              ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: ControlMenu<int>(
                  selected: category,
                  tooltip: t('Категория', 'Category'),
                  label: category < 0
                      ? t('Все категории', 'All categories')
                      : context.types[category],
                  options: [
                    (-1, t('Все категории', 'All categories')),
                    for (int i = 0; i < categories.length; i++)
                      (i, context.types[i]),
                  ],
                  onSelected: (value) => setState(() {
                    category = value;
                    skipped.clear();
                    previous = null;
                  }),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (pair == null) ...[
          Text(
            eligible < 2
                ? t(
                    'Нужны хотя бы две записи с личной оценкой.',
                    'At least two personally rated entries are required.',
                  )
                : t(
                    'В этом круге больше нет подходящих пар.',
                    'There are no more available pairs in this round.',
                  ),
          ),
          if (eligible >= 2)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: () => setState(() {
                  skipped.clear();
                  previous = null;
                }),
                child: Text(t('Начать новый круг', 'Start a new round')),
              ),
            ),
        ] else ...[
          TweenAnimationBuilder<double>(
            key: ValueKey(pair),
            tween: Tween(begin: .25, end: 1),
            duration: motion(context, 180),
            curve: Curves.easeOutCubic,
            builder: (_, opacity, child) =>
                Opacity(opacity: opacity, child: child),
            child: LayoutBuilder(
              builder: (_, layout) {
                final first = byId[pair.$1]!;
                final second = byId[pair.$2]!;
                final one = candidate(first, second);
                final two = candidate(second, first);
                return layout.maxWidth < 620
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 8,
                        children: [one, two],
                      )
                    : Row(
                        spacing: 10,
                        children: [
                          Expanded(child: one),
                          Expanded(child: two),
                        ],
                      );
              },
            ),
          ),
          Align(
            alignment: Alignment.center,
            child: TextButton.icon(
              icon: const Icon(Icons.skip_next_outlined),
              onPressed: () =>
                  setState(() => skipped.add(duelPair(pair.$1, pair.$2))),
              label: Text(t('Пропустить', 'Skip')),
            ),
          ),
        ],
        const SizedBox(height: 12),
        Row(
          spacing: 8,
          children: [
            Icon(Icons.emoji_events_outlined, color: context.accent),
            Expanded(
              child: Text(
                t('Личный топ по дуэлям', 'Personal duel ranking'),
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (top.isEmpty)
          Text(
            t(
              'Первый результат появится после выбора победителя.',
              'The first result will appear after you choose a winner.',
            ),
            style: TextStyle(color: context.muted),
          ),
        for (int i = 0; i < top.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: RowCard(
              highlight: i == 0,
              child: ListTile(
                leading: Text(
                  '${i + 1}',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: i == 0 ? context.accent : context.muted,
                  ),
                ),
                title: Text(top[i].title),
                subtitle: Text(
                  t(
                    'Победы: ${history.standings[top[i].id]!.wins} · Поражения: ${history.standings[top[i].id]!.losses}',
                    'Wins: ${history.standings[top[i].id]!.wins} · Losses: ${history.standings[top[i].id]!.losses}',
                  ),
                ),
                trailing: Text(
                  '${history.standings[top[i].id]!.points.round()}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
