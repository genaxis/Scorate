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
    const placeholder = Icon(Icons.bookmark_border, size: 32);
    return OutlinedButton(
      onPressed: () => vote(entry, other),
      style: const ButtonStyle(
        padding: WidgetStatePropertyAll(EdgeInsets.all(10)),
      ),
      child: Row(
        spacing: 12,
        children: [
          SizedBox(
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
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 5,
              children: [
                Text(
                  entry.title,
                  style: theme.textTheme.titleMedium,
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
                  Text(
                    score.toStringAsFixed(1),
                    style: TextStyle(color: widget.prefs.score(context, score)),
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
        Text(
          t('Что понравилось больше?', 'Which did you prefer?'),
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        Text(
          t(
            'Сравни оцениваемые произведения. Результаты дуэлей формируют отдельный топ и не меняют личные оценки.',
            'Compare rated entries. Duels build a separate ranking and do not change your personal ratings.',
          ),
          style: TextStyle(color: context.muted),
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: DropdownButton<int>(
            value: category,
            borderRadius: controlRadius,
            items: [
              DropdownMenuItem(
                value: -1,
                child: Text(t('Все категории', 'All categories')),
              ),
              for (int i = 0; i < categories.length; i++)
                DropdownMenuItem(value: i, child: Text(context.types[i])),
            ],
            onChanged: (value) => setState(() {
              category = value!;
              skipped.clear();
              previous = null;
            }),
          ),
        ),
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
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: () =>
                  setState(() => skipped.add(duelPair(pair.$1, pair.$2))),
              child: Text(t('Пропустить', 'Skip')),
            ),
          ),
        ],
        const Divider(height: 26),
        Text(
          t('Личный топ по дуэлям', 'Personal duel ranking'),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        if (top.isEmpty)
          Text(
            t(
              'Первый результат появится после выбора победителя.',
              'The first result will appear after you choose a winner.',
            ),
            style: TextStyle(color: context.muted),
          ),
        for (int i = 0; i < top.length; i++)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Text('${i + 1}'),
            title: Text(top[i].title),
            subtitle: Text(
              t(
                'Победы: ${history.standings[top[i].id]!.wins} · Поражения: ${history.standings[top[i].id]!.losses}',
                'Wins: ${history.standings[top[i].id]!.wins} · Losses: ${history.standings[top[i].id]!.losses}',
              ),
            ),
            trailing: Text('${history.standings[top[i].id]!.points.round()}'),
          ),
      ],
    );
  }
}
