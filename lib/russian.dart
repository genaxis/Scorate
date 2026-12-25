part of 'catalog.dart';

const _genres = {
  'action': 'Боевик',
  'adventure': 'Приключения',
  'animation': 'Анимация',
  'biography': 'Биография',
  'comedy': 'Комедия',
  'crime': 'Криминал',
  'documentary': 'Документальный',
  'drama': 'Драма',
  'family': 'Семейный',
  'fantasy': 'Фэнтези',
  'film-noir': 'Нуар',
  'history': 'Исторический',
  'horror': 'Ужасы',
  'music': 'Музыка',
  'musical': 'Мюзикл',
  'mystery': 'Детектив',
  'romance': 'Мелодрама',
  'sci-fi': 'Научная фантастика',
  'science fiction': 'Научная фантастика',
  'science fiction films': 'Научная фантастика',
  'sport': 'Спорт',
  'thriller': 'Триллер',
  'war': 'Военный',
  'western': 'Вестерн',
  'short': 'Короткометражный',
  'reality-tv': 'Реалити-шоу',
  'talk-show': 'Ток-шоу',
  'game-show': 'Телеигра',
  'news': 'Новости',
  'adult': 'Для взрослых',
  'anime': 'Аниме',
  'fiction': 'Художественная литература',
  'novel': 'Роман',
  'novels': 'Романы',
  'fiction, science fiction, general': 'Научная фантастика',
  'science-fiction': 'Научная фантастика',
  'fantasy fiction': 'Фэнтези',
  'detective and mystery stories': 'Детектив',
  'adventure stories': 'Приключения',
  'space opera': 'Космическая опера',
  'english literature': 'Английская литература',
  'american literature': 'Американская литература',
  'classics': 'Классика',
  'nonfiction': 'Нехудожественная литература',
  'poetry': 'Поэзия',
  'rock': 'Рок',
  'pop': 'Поп',
  'alternative': 'Альтернатива',
  'indie': 'Инди',
  'alternative rock': 'Альтернативный рок',
  'hard rock': 'Хард-рок',
  'metal': 'Метал',
  'dance': 'Танцевальная музыка',
  'electronic': 'Электронная музыка',
  'electro': 'Электронная музыка',
  'classical': 'Классическая музыка',
  'hip hop': 'Хип-хоп',
  'hip hop/rap': 'Хип-хоп / рэп',
  'rap/hip hop': 'Рэп / хип-хоп',
  'jazz': 'Джаз',
  'blues': 'Блюз',
  'folk': 'Фолк',
  'reggae': 'Регги',
  'country': 'Кантри',
  'soundtracks': 'Саундтреки',
  'soundtrack': 'Саундтрек',
  'soul': 'Соул',
  'punk': 'Панк',
  'world': 'Музыка мира',
  'r&b': 'Ритм-н-блюз',
  'strategy': 'Стратегия',
  'simulation': 'Симулятор',
  'casual': 'Казуальная игра',
  'sports': 'Спорт',
  'rpg': 'Ролевая игра',
};

String russianGenres(String text) => text
    .split(',')
    .map((s) => s.trim())
    .where((s) => s.isNotEmpty)
    .map((s) => _genres[s.toLowerCase()] ?? s)
    .toSet()
    .join(', ');

typedef _Russian = ({String name, String page, String summary});
final _translations = <String, _Russian>{};

(String, String)? _reference(Hit hit) {
  if (hit.source.startsWith('Cinemeta') &&
      RegExp(r'^tt[0-9]+$').hasMatch(hit.id)) {
    return ('P345', hit.id);
  }
  if (hit.category == 9 && RegExp(r'^/works/OL[0-9]+W$').hasMatch(hit.id)) {
    return ('P648', hit.id.split('/').last);
  }
  if (hit.category == 7 && RegExp(r'^[0-9]+$').hasMatch(hit.id)) {
    return ('P1733', hit.id);
  }
  return null;
}

Future<void> _resolve(List<Hit> hits) async {
  final refs = hits
      .map(_reference)
      .nonNulls
      .where((r) => !_translations.containsKey(r.$2))
      .toSet();
  if (refs.isEmpty) return;
  final property = refs.first.$1;
  final ids = refs
      .where((r) => r.$1 == property)
      .map((r) => '"${r.$2}"')
      .join(' ');
  // Match by catalogue ID, never by an ambiguous translated title.
  final query =
      '''SELECT ?id ?title ?article ?summary WHERE {
 VALUES ?id { $ids }
 ?item wdt:$property ?id; rdfs:label ?title .
 FILTER(LANG(?title)="ru")
 OPTIONAL {?article schema:about ?item; schema:isPartOf <https://ru.wikipedia.org/> .}
 OPTIONAL {?item schema:description ?summary . FILTER(LANG(?summary)="ru")}
 }''';
  try {
    final data = await api(
      Uri.https('query.wikidata.org', '/sparql', {
        'format': 'json',
        'query': query,
      }),
    ).timeout(const Duration(seconds: 5));
    for (final row in data['results']['bindings']) {
      final key = row['id']['value'] as String;
      final url = row['article']?['value'] as String? ?? '';
      final page = url.startsWith('https://ru.wikipedia.org/wiki/')
          ? Uri.decodeComponent(url.split('/wiki/').last)
          : '';
      if (_translations.length >= 500) {
        _translations.remove(_translations.keys.first);
      }
      _translations[key] = (
        name: row['title']['value'] as String,
        page: page,
        summary: row['summary']?['value'] as String? ?? '',
      );
    }
  } catch (_) {
    /* Keep original metadata when the translation service is offline. */
  }
}

Future<List<Hit>> localizedHits(List<Hit> hits, String lang) async {
  if (lang != 'ru' || hits.isEmpty) return hits;
  await _resolve(hits);
  return hits.map((h) {
    final ru = _translations[_reference(h)?.$2];
    return Hit(
      ru?.name ?? h.title,
      h.category,
      h.year,
      h.detail,
      id: h.id,
      poster: h.poster,
      description: h.description,
      genres: russianGenres(h.genres),
      source: h.source,
    );
  }).toList();
}

Future<Hit> enrich(Hit hit, String lang, {bool strict = false}) async {
  final data = await _details(hit, lang, strict: strict);
  if (lang != 'ru') return data;
  await _resolve([hit]);
  final info = _translations[_reference(hit)?.$2];
  var description = data.description, source = data.source;
  final cyrillic = RegExp('[А-Яа-яЁё]');
  if (info != null && !cyrillic.hasMatch(description)) {
    if (cyrillic.hasMatch(info.summary)) description = info.summary;
    if (info.page.isNotEmpty) {
      try {
        final wiki = await api(
          Uri.https('ru.wikipedia.org', '/w/api.php', {
            'action': 'query',
            'prop': 'extracts',
            'exintro': '1',
            'explaintext': '1',
            'exchars': '1300',
            'titles': info.page,
            'format': 'json',
          }),
        ).timeout(const Duration(seconds: 5));
        final extract = clean(wiki['query']['pages'].values.first['extract']);
        if (cyrillic.hasMatch(extract)) {
          description = extract;
          source +=
              ' · https://ru.wikipedia.org/wiki/${info.page} · CC BY-SA 4.0';
        }
      } catch (_) {}
    }
  }
  return Hit(
    info?.name ?? data.title,
    data.category,
    data.year,
    data.detail,
    id: hit.id,
    poster: data.poster,
    description: description,
    genres: russianGenres(data.genres),
    source: source,
  );
}
