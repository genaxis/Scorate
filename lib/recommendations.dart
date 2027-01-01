import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'library.dart';
import 'appearance.dart';
import 'preferences.dart';

const _aliases = {
  'комедия': 'comedy',
  'юмор': 'comedy',
  'семейный': 'family',
  'семейное': 'family',
  'мелодрама': 'romance',
  'романтика': 'romance',
  'приключения': 'adventure',
  'боевик': 'action',
  'фэнтези': 'fantasy',
  'фантастика': 'science fiction',
  'научная фантастика': 'science fiction',
  'экшен': 'action',
  'анимация': 'animation',
  'биография': 'biography',
  'стратегия': 'strategy',
  'ролевая игра': 'rpg',
  'sci-fi': 'science fiction',
  'триллер': 'thriller',
  'ужасы': 'horror',
  'детектив': 'mystery',
  'криминал': 'crime',
  'драма': 'drama',
  'документальный': 'documentary',
  'документальное': 'documentary',
  'психология': 'psychology',
  'философия': 'philosophy',
  'уютное': 'cozy',
  'уют': 'cozy',
  'атмосферное': 'atmospheric',
};

Map<String, String> _labels(String text) => {
  for (final label in text.split(RegExp('[,;·]')).map((part) => part.trim()))
    if (label.isNotEmpty)
      _aliases[label.toLowerCase()] ?? label.toLowerCase(): label,
};

final _minutes = RegExp(
  r'^(?:(?:runtime|duration|длительность)\s*:\s*)?(\d{1,4})\s*(?:min(?:utes?)?|мин(?:ут[аы]?)?)\.?$',
  caseSensitive: false,
);

int? durationMinutes(Entry entry) {
  if (entry.minutes > 0) return entry.minutes;
  for (final part in entry.credits.split('·')) {
    final match = _minutes.firstMatch(part.trim());
    if (match != null) {
      final minutes = int.parse(match[1]!);
      if (minutes > 0) return minutes;
    }
  }
  return null;
}

enum Mood {
  light({'comedy', 'family', 'romance', 'cozy'}),
  adventurous({'adventure', 'action', 'fantasy', 'science fiction'}),
  tense({'thriller', 'horror', 'mystery', 'crime'}),
  thoughtful({
    'drama',
    'documentary',
    'philosophy',
    'psychology',
    'atmospheric',
  });

  const Mood(this.labels);
  final Set<String> labels;

  String label(BuildContext context) => switch (this) {
    light => context.tr('Лёгкое', 'Light'),
    adventurous => context.tr('Приключенческое', 'Adventurous'),
    tense => context.tr('Напряжённое', 'Tense'),
    thoughtful => context.tr('Вдумчивое', 'Thoughtful'),
  };
}

typedef Recommendation = ({
  Entry entry,
  String? reason,
  double affinity,
  int? minutes,
});

class Recommendations {
  Recommendations(List<Entry> items)
    : _plans = items.where((entry) => entry.status == 0).toList() {
    for (final entry in items) {
      final score = entry.score;
      if (score == null || entry.status == 0) continue;
      for (final key in _features(entry).keys) {
        final (sum, count) = _ratings[key] ?? (0, 0);
        _ratings[key] = (sum + score - 5, count + 1);
      }
    }
  }

  final List<Entry> _plans;
  final _ratings = <(String, String), (double, int)>{};

  static Map<(String, String), String> _features(Entry entry) => {
    ('category', '${entry.category}'): '',
    for (final pair in _labels(entry.genres).entries)
      ('genre', pair.key): pair.value,
    for (final pair in _labels(entry.tags).entries)
      ('tag', pair.key): pair.value,
  };

  Map<String, String> get genres => {
    for (final entry in _plans) ..._labels(entry.genres),
  };

  List<Recommendation> suggest({
    int? category,
    String? genre,
    Mood? mood,
    int? maxMinutes,
  }) {
    final result = <Recommendation>[];
    for (final entry in _plans) {
      if (category != null && entry.category != category) continue;
      final minutes = durationMinutes(entry);
      if (maxMinutes != null && (minutes == null || minutes > maxMinutes)) {
        continue;
      }
      final genres = _labels(entry.genres);
      if (genre != null && !genres.containsKey(genre)) continue;
      if (mood != null &&
          ![
            ...genres.keys,
            ..._labels(entry.tags).keys,
          ].any(mood.labels.contains)) {
        continue;
      }
      var affinity = 0.0, strongest = 0.0, facets = 0;
      String? reason;
      for (final feature in _features(entry).entries) {
        final rating = _ratings[feature.key];
        if (rating == null) continue;
        final (sum, count) = rating;
        final weight = sum / (count + 1);
        if (feature.key.$1 == 'category') {
          affinity += weight * .25;
        } else {
          affinity += weight;
          facets++;
          if (weight > strongest) {
            strongest = weight;
            reason = feature.value;
          }
        }
      }
      result.add((
        entry: entry,
        reason: reason,
        affinity: affinity / max(1, facets),
        minutes: minutes,
      ));
    }
    return result..sort((a, b) {
      final byAffinity = b.affinity.compareTo(a.affinity);
      if (byAffinity != 0) return byAffinity;
      if (a.entry.favorite != b.entry.favorite) {
        return a.entry.favorite ? -1 : 1;
      }
      return a.entry.title.toLowerCase().compareTo(b.entry.title.toLowerCase());
    });
  }
}

Set<(String, String)> _similarityKeys(Entry entry) {
  final keys = Recommendations._features(
    entry,
  ).keys.where((f) => f.$1 != 'category').toSet();
  final credits = entry.credits.trim();
  if (credits.isEmpty) return keys;
  final labelled = RegExp(
    r'^(?:автор[ы]?|режисс[её]р|студия|author|director|studio):\s*',
    caseSensitive: false,
  );
  for (final part in credits.split(RegExp('[;·]'))) {
    final value = part.trim();
    if (labelled.hasMatch(value) ||
        entry.source.startsWith('Open Library · ') ||
        entry.source.startsWith('Steam · ')) {
      for (final name in value.replaceFirst(labelled, '').split(',')) {
        if (name.trim().isNotEmpty) keys.add(('creator', searchKey(name)));
      }
    }
  }
  return keys;
}

List<Entry> similarEntries(Entry current, List<Entry> items) {
  final features = _similarityKeys(current);
  if (features.isEmpty) return [];
  final matches = <(Entry, double)>[];
  for (final item in items) {
    if (item.id == current.id) continue;
    final other = _similarityKeys(item);
    final shared = features.intersection(other).length;
    if (shared > 0) {
      matches.add((
        item,
        shared / features.union(other).length +
            (item.category == current.category ? .2 : 0),
      ));
    }
  }
  matches.sort((a, b) {
    final similarity = b.$2.compareTo(a.$2);
    return similarity == 0
        ? (b.$1.score ?? -1).compareTo(a.$1.score ?? -1)
        : similarity;
  });
  return matches.take(12).map((match) => match.$1).toList();
}

class RecommendationsPage extends StatefulWidget {
  const RecommendationsPage(
    this.items,
    this.onOpen, {
    super.key,
    required this.onQueue,
  });
  final ValueChanged<List<Entry>> onQueue;
  final List<Entry> Function() items;
  final Future<void> Function(Entry) onOpen;

  @override
  State<RecommendationsPage> createState() => _RecommendationsPageState();
}

class _RecommendationsPageState extends State<RecommendationsPage> {
  late var engine = Recommendations(widget.items());
  final random = Random();
  int? category, maxMinutes;
  Mood? mood;
  String? genre, picked;

  @override
  Widget build(BuildContext context) {
    final t = context.tr;
    final suggestions = engine.suggest(
      category: category,
      genre: genre,
      mood: mood,
      maxMinutes: maxMinutes,
    );
    final selected = suggestions
        .where((match) => match.entry.id == picked)
        .firstOrNull;
    final genres = engine.genres.entries.toList()
      ..sort((a, b) => a.value.toLowerCase().compareTo(b.value.toLowerCase()));

    Widget filter<T>(
      String label,
      T? value,
      List<(T, String)> options,
      ValueChanged<T?> change,
    ) => SizedBox(
      width: 185,
      child: ControlMenu<T?>(
        fieldWidth: 185,
        tooltip: label,
        selected: value,
        options: [(null, t('Любой', 'Any')), ...options],
        onSelected: (next) => setState(() {
          picked = null;
          change(next);
        }),
      ),
    );

    Widget tile(Recommendation suggestion, {bool highlighted = false}) {
      final item = suggestion.entry;
      final reason = suggestion.reason;
      final minutes = suggestion.minutes;
      return ListTile(
        selected: highlighted,
        leading: Icon(highlighted ? Icons.auto_awesome : Icons.bookmark_border),
        title: Text(item.title),
        subtitle: Text(
          [
            context.types[item.category],
            if (minutes != null) '$minutes ${t('мин', 'min')}',
            if (reason != null)
              t('По вашим оценкам: $reason', 'Based on ratings: $reason'),
          ].join(' · '),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () async {
          await widget.onOpen(item);
          if (!mounted) return;
          setState(() {
            engine = Recommendations(widget.items());
            if (!engine.genres.containsKey(genre)) genre = null;
          });
        },
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(t('Что выбрать сегодня?', 'What to pick today?')),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 850),
          child: ListView(
            padding: const EdgeInsets.all(14),
            children: [
              Text(
                t(
                  'Подборка из ваших планов на основе оценок в библиотеке.',
                  'Suggestions from your watchlist based on your library ratings.',
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 10,
                children: [
                  filter(
                    t('Категория', 'Category'),
                    category,
                    context.types.indexed.toList(),
                    (v) => category = v,
                  ),
                  filter(t('Настроение', 'Mood'), mood, [
                    for (final item in Mood.values) (item, item.label(context)),
                  ], (v) => mood = v),
                  filter(t('Жанр', 'Genre'), genre, [
                    for (final item in genres) (item.key, item.value),
                  ], (v) => genre = v),
                  filter(t('Длительность', 'Duration'), maxMinutes, [
                    for (final time in [30, 60, 90, 120, 180])
                      (time, t('До $time мин', 'Up to $time min')),
                  ], (v) => maxMinutes = v),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  FilledButton.icon(
                    onPressed: suggestions.isEmpty
                        ? null
                        : () {
                            final alternatives = suggestions
                                .where((match) => match.entry.id != picked)
                                .take(4)
                                .toList();
                            setState(
                              () => picked = alternatives.isEmpty
                                  ? suggestions.first.entry.id
                                  : alternatives[random.nextInt(
                                          alternatives.length,
                                        )]
                                        .entry
                                        .id,
                            );
                          },
                    icon: const Icon(Icons.shuffle),
                    label: Text(
                      selected == null
                          ? t('Предложить вариант', 'Suggest a pick')
                          : t('Другой вариант', 'Pick another'),
                    ),
                  ),
                  if (suggestions.isNotEmpty)
                    TextButton.icon(
                      onPressed: () => widget.onQueue([
                        if (selected != null) selected.entry,
                        for (final match in suggestions)
                          if (match.entry.id != picked) match.entry,
                      ]),
                      icon: const Icon(Icons.playlist_add),
                      label: Text(t('Добавить в очередь', 'Add to queue')),
                    ),
                ],
              ),
              if (selected != null) tile(selected, highlighted: true),
              const Divider(height: 24),
              if (suggestions.isEmpty)
                Text(
                  t(
                    'В планах нет записей по этим условиям.',
                    'Nothing on your watchlist matches these filters.',
                  ),
                )
              else
                for (final match
                    in suggestions
                        .where((match) => match.entry.id != picked)
                        .take(12))
                  tile(match),
            ],
          ),
        ),
      ),
    );
  }
}
